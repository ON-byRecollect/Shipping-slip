【Claude発行／対象: PC版 ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】
# のべるん for Mac（Space slug: noberun）変更指示書：作品の保存を save_work に切り替える

> 【前提】共有DBに `supabase-save-work.sql` が実行済みであること（関数 `save_work` / `delete_work` がある）。
> 【方針】以下を**このとおりに**適用する。改変・追加の「改善」はしない。対象は `server/src/actions.ts`・`server/src/schema.ts`・`drizzle/`・`client/src/App.tsx` のみ。
> 【目的】データ契約書 v1 §7：作品の書き込み経路を Supabase の関数 `save_work` / `delete_work` に一本化する（`novel_works` への直接の POST / PATCH をやめる）。他の端末の変更とはクラウド側でサブタイトル単位に合わせ込まれる。

---

## 1. マイグレーションを追加（`drizzle/0007_add_work_base_kind.sql`）
```sql
ALTER TABLE `works` ADD COLUMN `base_kind` text DEFAULT 'saved' NOT NULL;
```
（`drizzle/meta/_journal.json` にも通常の手順で登録する。）

## 2. `server/src/schema.ts`：`works` に1列追加
`dirty` の行の直後に追加：
```ts
  // Which cloud snapshot remoteVer refers to: 'saved' = the stored version,
  // 'sent' = what this device sent when that save was merged while it was
  // still being edited (save_work's p_base_kind). Data contract v1 §7.
  baseKind: text("base_kind").notNull().default("saved"),
```

## 3. `server/src/actions.ts`

### 3-1. `pushWorkToCloud` と `resolveConflict` を丸ごと置き換える
既存の `async function pushWorkToCloud(...) { ... }` と `async function resolveConflict(...) { ... }` を削除し、次を入れる：
```ts
/* Data contract v1 §7: every write to novel_works goes through the cloud
 * functions save_work / delete_work. save_work merges concurrent edits per
 * chapter on the server and returns the merged work. */
type SaveResult = { status: "saved" | "merged" | "conflict"; ver: number; data?: unknown; copies?: number };
async function cloudRpc<T>(token: string, fn: string, args: Record<string, unknown>): Promise<T> {
  return cloudRestJson<T>(token, `rpc/${fn}`, { method: "POST", body: JSON.stringify(args) });
}

async function pushWorkToCloud(
  ctx: Ctx,
  token: string,
  workId: string,
  depth = 0,
): Promise<"pushed" | "merged" | "conflict"> {
  const db = ctx.db<typeof schema>();
  const full = await loadWorkFull(ctx, workId);
  if (!full) return "pushed";
  const w = full.work;
  const stamp = w.updatedAt; // to detect edits made while the request was in flight
  const res = await cloudRpc<SaveResult>(token, "save_work", {
    p_id: w.id,
    p_base_ver: w.remoteVer ?? null,
    p_data: workToRemote(full),
    p_base_kind: w.baseKind === "sent" ? "sent" : "saved",
  });
  const now = (await db.select().from(schema.works).where(eq(schema.works.id, w.id)).limit(1))[0];
  const editedMeanwhile = !!now && now.updatedAt !== stamp;
  if (res.status === "saved") {
    await db
      .update(schema.works)
      .set({ remoteVer: res.ver, baseKind: "saved", dirty: editedMeanwhile ? 1 : 0 })
      .where(eq(schema.works.id, w.id));
    return "pushed";
  }
  if (res.status === "merged") {
    if (!editedMeanwhile) {
      await applyRemoteWork(ctx, { id: w.id, data: res.data, updated_at: res.ver });
    } else {
      // Keep the local edits; the next push uses what was sent as its base.
      await db
        .update(schema.works)
        .set({ remoteVer: res.ver, baseKind: "sent", dirty: 1 })
        .where(eq(schema.works.id, w.id));
    }
    return res.copies ? "conflict" : "merged";
  }
  // status "conflict": the server had no base to merge against (rare).
  // The original rule applies: the cloud version wins and the local version
  // is kept as a copy named 「（この端末の版）」.
  if (depth >= 2) throw new CloudFail(409, "conflict", "同期が競合しました");
  await keepLocalCopy(ctx, token, full, { id: w.id, data: res.data, updated_at: res.ver }, depth + 1);
  return "conflict";
}

async function keepLocalCopy(
  ctx: Ctx,
  token: string,
  full: { work: WorkRow; chapters: ChapterRow[] },
  remote: RemoteRow,
  depth: number,
) {
  const db = ctx.db<typeof schema>();
  const copyId = uid();
  const now = Date.now();
  await db.insert(schema.works).values({
    id: copyId,
    title: `${full.work.title || "無題の作品"}（この端末の版）`,
    synopsis: full.work.synopsis,
    cover: full.work.cover,
    materials: full.work.materials,
    memo: full.work.memo,
    createdAt: now,
    updatedAt: now,
    remoteVer: null,
    baseKind: "saved",
    dirty: 1,
  });
  for (let i = 0; i < full.chapters.length; i++) {
    const c = full.chapters[i];
    if (!c) continue;
    await db.insert(schema.chapters).values({
      id: uid(),
      workId: copyId,
      title: c.title,
      body: c.body,
      goal: c.goal,
      marks: c.marks,
      done: c.done,
      sort: i,
      updatedAt: c.updatedAt,
    });
  }
  await applyRemoteWork(ctx, remote);
  await pushWorkToCloud(ctx, token, copyId, depth);
}
```

### 3-2. `pushDeleteToCloud` を置き換える
```ts
async function pushDeleteToCloud(token: string, id: string, ver: number) {
  // status "changed" = edited on another device first: not deleted, comes back on the next pull.
  await cloudRpc<{ status: string }>(token, "delete_work", { p_id: id, p_base_ver: ver });
}
```

### 3-3. `applyRemoteWork`：`fields` に1行追加
`dirty: 0,` の直後に `baseKind: "saved",` を追加する。

### 3-4. `syncNow` の `catch` 内：関数が無い場合の表示を追加
`if (e.code === "PGRST205" || e.status === 404) {` の**直前**に追加：
```ts
          if (e.code === "PGRST202") {
            return {
              status: "notable" as const,
              message: "クラウドの保存用の関数（save_work）がまだ作成されていません",
              ...zero,
            };
          }
```

### 3-5. `syncNow` の push ループ：戻り値の数え方
`const res = await pushWorkToCloud(ctx, token, w.id);` の後の
```ts
          if (res === "conflict") conflicts++;
          else pushed++;
```
は**そのまま**でよい（"merged" は pushed に数える）。

## 4. `client/src/App.tsx`：編集のあと数秒で同期する
（スマホ版と同じく、編集が止まって数秒でクラウドへ送る。合わせ込みが起きる機会を減らす。）

### 4-1. `const sync = useMutation({` に mutationKey を追加
```ts
  const sync = useMutation({
    mutationKey: ["sync"],
    mutationFn: async () => await syncOnce(),
```

### 4-2. 「Keep the cloud sync running regardless of which cards are visible.」の `useEffect` を次に置き換える
```tsx
  // Keep the cloud sync running regardless of which cards are visible,
  // and sync 5 s after the last successful edit (data contract v1 §8).
  useEffect(() => {
    if (!signedIn) return;
    const run = () => {
      void syncOnce().then(() => {
        void queryClient.invalidateQueries({ queryKey: ["works"] });
      });
    };
    run();
    const t = setInterval(() => {
      if (!document.hidden) run();
    }, 60_000);
    let soon: ReturnType<typeof setTimeout> | undefined;
    const unsub = queryClient.getMutationCache().subscribe((ev) => {
      if (ev.type !== "updated" || ev.action.type !== "success") return;
      if (ev.mutation.options.mutationKey?.[0] === "sync") return;
      clearTimeout(soon);
      soon = setTimeout(run, 5000);
    });
    window.addEventListener("focus", run);
    return () => {
      clearInterval(t);
      clearTimeout(soon);
      unsub();
      window.removeEventListener("focus", run);
    };
  }, [signedIn, queryClient]);
```

## 5. 適用後の確認（Muse が行う）
1. ビルドが通り、アプリが開くこと。
2. 作品の本文を少し編集し、5〜10秒後に `syncNow` の結果が "同期しました" になること（エラーにならないこと）。
3. Claude（スマホ版）側の確認依頼が来たら、指定の操作を行って結果を報告する。
