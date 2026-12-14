# のべるん データ契約書 v2（スマホ版 ⇄ PC版 共有）

最終更新: 2026-12-14（v2：PC版・共有DBの変更権限を Claude と Muse の両方に開放・利用者の指示） ／ 対象: スマホ版（GitHub Pages：`ON-byRecollect/Shipping-slip` の `shipping-check-v8q2m9z4x.html`）と PC版（Muse Space「のべるん for Mac」slug: `noberun`）が共有する一切のデータ・業務ルール・権限・手順。
**この文書は、両アプリが共有するデータ・ルールの現状をまとめた資料。正本はコード。[共有]を変えたときは、変えた側がこの契約書も更新すると、もう一方が追従しやすい（任意）。**

---

## 0. 変更の分類タグ（すべての変更に必須）
- **[共有]** … データ構造・enum・業務ルール・共通ロジックに関わる変更。**両アプリ＋必要なら共有DBを“対で”対応**。
- **[PC専用]** … PC版(Muse)だけのUI/画面/機能。
- **[スマホ専用]** … スマホ版だけのUI/レイアウト/操作性。
- UI/レイアウトは各アプリ独立。ただし「**見た目は違うが同じデータを触る業務ルール**」は必ず[共有]（←事故多発ゾーン）。

---

## 1. 権限・オーナーシップ（v2・2026-12-14）
**原則：PC版と共有DBは、Claude と Muse のどちらも自由に変更・反映できる。スマホ版は Claude のみ。**

| 対象 | 変更（書き換える） | 反映（デプロイ/実行） |
|---|---|---|
| **スマホ版**（単一HTML＋素のJavaScript／GitHub Pages） | **Claude のみ** | **Claude のみ**（Muse はリポジトリにアクセスできない） |
| **PC版**（Muse Space「のべるん for Mac」：React＋TypeScript、ローカルSQLite） | **Claude・Muse どちらも可** | **Muse**（Claude は Space に直接反映できないため、Claude の変更は指示書として渡し Muse が適用する） |
| **共有DB**（Supabase のスキーマ/関数/権限/Storage＝DDL） | **Claude・Muse どちらも可** | **Muse**（Claude は実行できないため、Claude の SQL は Muse が実行する） |

補足：
- 目印（マーカー）・事前承認・利用者の中継は**不要**。[共有]の変更を含め、各自の判断で変更・反映してよい。
- 「コード変更」＝ソース/構造/DDLの書き換え。データの読み書き・関数(RPC)呼び出しはランタイム。

---

## 2. 編集の進め方（参考・任意）
- 変更の分類（§0）を意識すると、もう一方のアプリへの影響に気づきやすい。
- [共有]の変更（データ構造・enum・共有関数の入出力・業務ルール）は、片側だけで変えるともう一方のアプリが動かなくなることがある。必要なら、もう一方の担当に知らせて追従してもらう（スマホ版は Claude、PC版は Claude か Muse）。
- 共有DBの関数・列を変えるときは、先に新しいものを用意 → 両アプリを切り替え → 古いものを閉じる、の順にすると止まりにくい。

---

## 3. 目印（マーカー）
- v2 で廃止。v1 で発行した目印付きの指示書・SQL（`docs/muse/` と `supabase-*.sql`）は、導入の記録として残す。

---

## 4. 各者のルール
### Claude
- スマホ版の唯一の変更者。PC版・共有DBは指示書/SQLを作成して Muse に渡す（Muse が適用/実行）。目印・事前承認は不要。

### Muse
- PC版のコードと共有DB（SQL/DDL）を**自分で書き換え、反映してよい**。Claude が渡した指示書・SQL の適用/実行も引き続き行う。
- スマホ版には触れない（アクセス手段がない）。
- ランタイム（データ操作）も従来どおり：作品・サブタイトルの追加・編集・削除、執筆完了チェック、設定資料の追加・削除、作品メモ、同期（`save_work` / `delete_work` の呼び出しを含む）、履歴の整理（`prune_work_history` の呼び出し。週1回の定期実行を含む）、校正・執筆相談、サポートチャット巡回・報告。

### 利用者
- 全体の決定者。どちらに何を頼むかを決める。

---

## 5. 共有ストア（Supabase）
- プロジェクト/接続: `https://olnbxdfqzjjnigjlsazj.supabase.co`（Supabase 上のプロジェクト名「inventory-db」）
- アクセス: PostgREST・Storage・Auth に **anon public キー＋ログインしたユーザーのトークン**のみ。**service_role をクライアントに置かない**。データは行レベルセキュリティ（RLS）で本人だけに制限。
- ログイン: メールアドレス＋パスワード（Supabase Auth）。両アプリとも**同じアカウント**でログインする。
- 本体データ: テーブル `novel_works`（1行＝1作品）＋ 履歴 `novel_work_history` ＋ Storage バケット `novel-materials`。

### 5-1. `novel_works`（作品）
| 列 | 型 | 意味 |
|---|---|---|
| `id` | text PK | 作品ID（英数字・`_`・`-`、64文字まで。`Date.now().toString(36)+乱数` で採番） |
| `user_id` | uuid | 持ち主（`auth.uid()`） |
| `data` | jsonb | 作品の中身（下の形） |
| `updated_at` | bigint | **クラウド上の版番号**（ミリ秒。`save_work` だけが進める） |
| `deleted` | boolean | 削除済みの印（中身は `{}`。他の端末に削除を伝える） |
| `created_at` | timestamptz | 行の作成日時 |

読み取り＝`select=id,updated_at,deleted` で一覧 → 版番号が手元と違う作品だけ `select=id,data,updated_at` で取得。
書き込み＝**`save_work` / `delete_work` だけ**（§7）。

**`data` の形（両アプリ厳守）**
```
work = {
  id, title, synopsis, cover,            // cover = 表紙画像の data URL（JPEG、長辺900px以下）または ''
  created, updated,                      // ミリ秒。updated＝最後に編集した時刻（メニューの並び順に使う）
  chapters: [chapter, ...],              // 並び順＝配列の順
  materials: [material, ...],            // 設定資料
  memo: [memoCard, ...]                  // 作品メモ（PC版の機能。スマホ版は表示しないが消さない）
}
chapter  = { id, title, body, goal, marks: [[start, end], ...], done, created?, updated }
           // body＝本文（ルビ記法 ｜漢字《かんじ》 を含む）、goal＝目標文字数（0以上の整数）、
           // marks＝黄色マーカーの文字位置、done＝執筆完了チェック（true/false）、updated＝本文を最後に編集した時刻
material = { id, name, size, path, added } // path＝Storage 上の "<userId>/<workId>/<materialId>.pdf"
memoCard = { id, x, y, w, text }
```
- **知らない項目は消さない**。送らなかった項目は `save_work` がクラウドの値を残す（片方のアプリにしかない項目もそのまま共存できる）。
- 項目を足すのは [共有] 変更（本書を更新）。項目の削除・改名はしない。

### 5-2. `novel_work_history`（履歴）
- 列: `id`(identity), `work_id`, `user_id`, `ver`, `kind`（`saved`＝保存された版／`sent`＝合わせ込みになった送信／`deleted`＝削除前の中身）, `data`, `created_at`。
- 書き込みは `save_work` / `delete_work` だけ。各作品の新しい40件を残す。アプリは読み取り専用（復旧に使える）。
- 例外：古い行の削除は `prune_work_history(p_dry_run)` だけで行える。消えるのは「本人の行のうち、各作品の新しい40件を超えた行」に限られ、件数は関数内で固定されている。表への直接の DELETE は不可（権限なし）。`p_dry_run: true` は件数を数えるだけで消さない。通常は `save_work` が40件に整理しているため、削除0件が正常。

### 5-3. Storage バケット `novel-materials`（設定資料のPDF）
- 非公開、1ファイル50MBまで、PDFのみ。パスの先頭フォルダ＝`auth.uid()` の人だけが読み書きできる。
- アップロード: `POST /storage/v1/object/novel-materials/<path>`（`x-upsert: true`）／取得: `GET /storage/v1/object/authenticated/novel-materials/<path>`／削除: `DELETE`。
- **作品データを送る前に**PDFをアップロードする（他の端末で「まだ届いていない」状態を減らす）。

---

## 6. enum（固定値・勝手に変えない）
- `save_work` の `p_base_kind`: `saved`｜`sent`
- `save_work` の戻り `status`: `saved`｜`merged`｜`conflict`
- `delete_work` の戻り `status`: `deleted`｜`changed`
- `novel_work_history.kind`: `saved`｜`sent`｜`deleted`
- `prune_work_history` の戻り: `{status: "ok", deleted: 件数, dry_run: true|false, keep: 40}`
- `chapter.done`: `true`（執筆完了）｜`false`（執筆中）
- 合わせ込みで作るサブタイトル名の接尾辞: `（別の端末の版）`／基準が無いときの作品コピーの接尾辞: `（この端末の版）`

---

## 7. 共有ロジック（統一の要）

### 7-1. 作品の保存・削除と、同時編集の合わせ込み
- **統一対象**: 作品の書き込みと、2つの端末で同じ作品を変更したときの扱い（以前は各アプリが作品まるごとをコピーしていた）。
- **集約先**: Supabase の関数
  - `save_work(p_id text, p_base_ver bigint, p_data jsonb, p_base_kind text default 'saved') → jsonb`
  - `delete_work(p_id text, p_base_ver bigint) → jsonb`
  （SQL: `supabase-save-work.sql`。内部の部品は外から呼べない `noverun_private` スキーマ）
- **仕様**:
  1. 行をロックして処理（同時に来ても順番に処理される）。版番号はサーバーで `max(現在時刻ms, 今の版+1)` に進める。
  2. 新規 → そのまま保存（`saved`）。
  3. `p_base_ver` が今の版と同じ（＝他の端末の変更なし）、またはクラウドで削除済み → そのまま保存・復活（`saved`）。
  4. 違う → 履歴から「送り手が元にした版」を探し、**3者合わせ込み**して保存（`merged`、合わせ込んだ `data` を返す）：
     - 作品の項目（作品名・あらすじ・表紙・作品メモ等）: 片方だけが変えていればその値。両方が変えていたら今送ってきた側。
     - サブタイトル（id ごと）: 片方だけが変えていればその版。両方が変えていたら項目ごとに合わせ込み、**本文が両方で違う形に変わっていたら送ってきた側を残し、クラウド側を「（別の端末の版）」として直後に追加**（`copies` に数を返す）。マーカーは本文と組で採る。
     - サブタイトルの追加・削除: 追加は残す。片方で削除・もう片方で未変更なら削除。削除されたが他方で編集されていたら残す。
     - 並び順: 元からあったサブタイトル同士の順番を変えた側の順番。追加分は後ろ。
     - 設定資料（id ごと）: 追加は残す。どちらかで削除されたものは削除。
  5. 元にした版が履歴に無い → `conflict`（今のクラウドの版を返す）。アプリは従来どおり手元の版を「（この端末の版）」として別作品で保存し、クラウドの版を採用する。
  6. `delete_work`: 版が一致したときだけ削除（削除前の中身を履歴に残す）。一致しなければ `changed`（削除しない）。
- **呼び出し規約（両アプリ共通）**:
  - `p_base_ver` = 手元の作品が元にしたクラウドの版（未送信の新規は `null`）。
  - 戻りが `saved` → 手元の版番号を `ver` にする。
  - `merged` → 送信中に手元で編集していなければ、返ってきた `data` と `ver` で手元を置き換える。編集していたら手元を残し、版番号を `ver`・`p_base_kind` を `sent` にして**もう一度送る**。
  - `conflict` → 上の 5。
  - 関数が無い（PostgREST の `PGRST202`）→ 同期を止め「クラウドの保存用の関数（save_work）がまだ作成されていません」と表示。
- **このロジックで書いてよいのはこの経路だけ**: `novel_works` への直接の INSERT / UPDATE / DELETE は禁止（`supabase-lock-direct-writes.sql` で権限ごと閉じる）。

---

## 8. 共有の業務ルール（[共有]・UI個別にしない）
1. **保存の条件**: 作品名と、すべてのサブタイトル名が入力されている作品だけクラウドに送る。空のまま離れたら、保存済みの名前に戻すか破棄する。
2. **文字数**: ルビ記法（`｜漢字《かんじ》`／`漢字《かんじ》`）を除き、空白・改行を除いて、書記素（見た目の1文字）単位で数える。作品の目標＝サブタイトルの目標の合計、作品の文字数＝サブタイトルの文字数の合計。表示は `文字数/目標`（例 `10/1000`）。
3. **ルビ記法**: `｜親文字《ルビ》`（親文字・ルビとも1〜50文字）。漢字だけの親文字は `｜` を省略できる。
4. **マーカー**: `marks` は本文の文字位置 `[開始, 終了)`。本文を編集したら位置をずらす。
5. **同期のタイミング**: 編集が止まって数秒（スマホ版1.5秒、PC版5秒）で保存・送信。加えて定期（スマホ版45秒、PC版60秒）とアプリに戻ったときに取得。
6. **メニューの並び順**: 作品は `updated` の新しい順。
7. **削除**: 作品の削除は `delete_work`。設定資料を削除したら Storage のPDFも消す（未送信ならキューから外す）。
- 補足：データ操作・関数呼び出しは「コード変更」ではなくランタイム（§4-Muse）。

---

## 9. 技術上の決まり（現状の仕組み）／ [共有]変更の参考チェックリスト
**現状の仕組み（変える場合は両アプリの追従が必要）**
- `data` の項目名・アイテムの形・enum・テーブル列・共有関数の入出力を片側だけで変えると、もう一方のアプリが壊れることがある。
- `novel_works` は `save_work` / `delete_work` 経由でだけ書ける（直接の書き込みは権限で閉じている）。
- `novel_work_history` の削除は `prune_work_history` 経由（表への直接の DELETE は権限なし）。
- 秘密鍵（service_role 等）はクライアントに置かない。
- PC版固有データ（ローカルの `chat_messages`・`proof_checks`・`auth_session`・同期用の `sync_tombs` / `pending_uploads` / `pending_file_dels`）を共有データと混同する。

**[共有]変更の参考チェックリスト（任意）**
- [ ] もう一方のアプリへの影響を確認した
- [ ] 必要ならこの契約書を更新した
- [ ] もう一方の担当に知らせた
- [ ] 両アプリで同じ操作の結果が一致することを確認した

---

## 10. アプリ固有（共有しない）
- **PC専用**: 6枚のカード画面（メニュー／お手本／本文／サポートチャット／作品メモ／設定資料）、リアルタイム校正（`proof_checks`）、執筆相談チャット（`chat_messages`）、サポートチャット橋渡し巡回（30分ごと・8〜22時）、作品メモの編集画面、バックアップの読み込み、横書きのみ。
- **スマホ専用**: iPhone/iPad/Mac 向けレイアウト（設定資料は右の列／縦長画面では下の段）、縦書き、プレビュー、集中モード、文字サイズ、回転時の表示補正、ログイン画面、バックアップの書き出し。

### 付記
- 導入記録（2026-12-05〜06）：共有DBに `supabase-save-work.sql` を実行（Muse）→ スマホ版 `APP_VERSION 2026.12.05-1` 公開（Claude）→ PC版に指示書 `docs/muse/pc-save-work-instruction.md` を適用（Muse）→ 両アプリで「別々のサブタイトルの同時編集」「同じサブタイトルの同時編集」「削除」の結果一致を確認 → `supabase-lock-direct-writes.sql` で直接の書き込みを閉じる（Muse）。
- 改訂（2026-12-11）：履歴の整理用に `supabase-prune-history.sql`（`prune_work_history`）を追加（Muse が実行）。§4・§5-2・§6・§9 を更新。
- 改訂（2026-12-11）：PC版の `trimWorkHistory` を `prune_work_history` 呼び出しに切り替え（指示書 `docs/muse/pc-trim-history-instruction.txt`・Muse が適用）。保持は各作品の最新40件に統一。
- `chapter.created` はスマホ版だけが付ける（PC版は送らないが、§5-1 のとおり消えない）。
- 正本はコード。[共有]を変えるたびに本書の版を上げ、両アプリへ反映する。
- 改訂（2026-12-14・v2）：利用者の指示により、PC版と共有DBの変更権限を Claude と Muse の両方に開放。目印・事前承認・利用者の中継を廃止。スマホ版は Claude のみ（変更なし）。
