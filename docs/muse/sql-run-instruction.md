【Claude発行／対象: 共有DB ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】

# のべるん：Supabase で SQL を実行してください（データ契約書 v1 §7）

【依頼】下の SQL ①（必須）と SQL ②（設定資料のPDF置き場。作成済みなら不要）を、のべるんの Supabase プロジェクト（https://olnbxdfqzjjnigjlsazj.supabase.co）の SQL Editor で、①→② の順に実行してください。
- 内容は一字一句そのまま実行し、変更・追加はしないでください。どちらも何度実行しても安全です。
- のべるん for Mac（PC版）のコードはまだ変更しないでください（PC版の指示書は、このあと別途お渡しします）。

【実行後の確認】次の SQL を実行し、結果を報告してください。
```sql
select
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('save_work', 'delete_work')) as rpc_functions,     -- 2 になること
  (select count(*) from public.novel_work_history) as history_rows,                                 -- 作品数（削除済みを除く）と同じになること
  (select count(*) from public.novel_works where not deleted) as live_works,
  (select count(*) from storage.buckets where id = 'novel-materials') as materials_bucket;         -- 1 になること
```
エラーが出た場合は、エラーメッセージ全文をそのまま報告してください（自分で SQL を直さないこと）。

---

## SQL ①：supabase-save-work.sql（必須）
```sql
-- 【Claude発行／対象: 共有DB ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】
-- のべるん：作品の保存を1か所にまとめる（データ契約書 v1 §7）
-- スマホ版・PC版は、作品の保存と削除をこの関数（save_work / delete_work）経由でだけ行う。
-- 2つの端末で同じ作品を変更していたときは、この関数の中でサブタイトル単位で合わせ込む。
-- Supabase ダッシュボード → SQL Editor に貼り付けて「Run」を押す（1回だけ。何度実行しても安全）。

-- ---------- 1. 変更の履歴（合わせ込みの基準と、取り消し・復旧用） ----------
create table if not exists public.novel_work_history (
  id          bigint generated always as identity primary key,
  work_id     text not null,
  user_id     uuid not null default auth.uid(),
  ver         bigint not null,
  kind        text not null check (kind in ('saved', 'sent', 'deleted')),
  data        jsonb not null,
  created_at  timestamptz not null default now()
);
create index if not exists novel_work_history_lookup on public.novel_work_history (user_id, work_id, ver);

alter table public.novel_work_history enable row level security;
drop policy if exists "novel_work_history_select_own" on public.novel_work_history;
create policy "novel_work_history_select_own" on public.novel_work_history
  for select to authenticated using (user_id = auth.uid());
revoke all on public.novel_work_history from anon, authenticated;
grant select on public.novel_work_history to authenticated;  -- 書き込みは下の関数だけ

-- 今ある作品を、合わせ込みの基準として履歴に登録しておく
insert into public.novel_work_history (work_id, user_id, ver, kind, data)
select w.id, w.user_id, w.updated_at, 'saved', w.data
from public.novel_works w
where not w.deleted
  and not exists (select 1 from public.novel_work_history h
                  where h.work_id = w.id and h.user_id = w.user_id and h.ver = w.updated_at and h.kind = 'saved');

-- ---------- 2. 合わせ込みの部品（外からは呼べない場所に置く） ----------
create schema if not exists noverun_private;
revoke all on schema noverun_private from public, anon, authenticated;

-- 3者比較：片方だけが変えていればその値、両方が変えていれば今保存しようとしている側（c）
create or replace function noverun_private.pick3(b jsonb, s jsonb, c jsonb)
returns jsonb language sql immutable as $$
  select case when c is not distinct from b then s else c end
$$;

-- サブタイトル1つの3者合わせ込み。本文が両方で違う形に変わっていたら、クラウド側を別のサブタイトルとして残す
create or replace function noverun_private.merge_chapter(b jsonb, s jsonb, c jsonb, ver bigint, out merged jsonb, out copy jsonb)
language plpgsql immutable as $$
declare
  k text; v jsonb; body_from text;
begin
  copy := null;
  b := coalesce(b, '{}'::jsonb);
  if c is not distinct from b then merged := s; return; end if;
  if s is not distinct from b or s = c then merged := c; return; end if;
  -- 両方が変更：本文はどちらの版を使うか
  if s->'body' is not distinct from c->'body' then body_from := 'same';
  elsif s->'body' is not distinct from b->'body' then body_from := 'c';
  elsif c->'body' is not distinct from b->'body' then body_from := 's';
  else body_from := 'conflict';
  end if;
  merged := '{}'::jsonb;
  for k in select key from (select jsonb_object_keys(b) as key union select jsonb_object_keys(s) union select jsonb_object_keys(c)) t loop
    if k = 'body' or k = 'marks' then
      -- マーカーは本文と組で動く（本文を採った側のマーカーを使う）
      v := case body_from when 's' then s->k when 'same' then noverun_private.pick3(b->k, s->k, c->k) else c->k end;
    elsif k = 'updated' then
      v := to_jsonb(greatest(coalesce((s->>'updated')::numeric, 0), coalesce((c->>'updated')::numeric, 0)));
    else
      v := noverun_private.pick3(b->k, s->k, c->k);
    end if;
    if v is not null then merged := merged || jsonb_build_object(k, v); end if;
  end loop;
  if body_from = 'conflict' then
    copy := s || jsonb_build_object('id', (s->>'id') || '-' || ver::text,
                                    'title', coalesce(s->>'title', '') || '（別の端末の版）');
  end if;
end $$;

-- 送り手が知らない項目（送ってこなかった項目）は消さずにクラウドの値を残す（作品・サブタイトルとも）
create or replace function noverun_private.fill_missing(cur jsonb, inc jsonb)
returns jsonb language sql immutable as $$
  select case when jsonb_typeof(inc->'chapters') = 'array' then
    (coalesce(cur, '{}'::jsonb) || inc) || jsonb_build_object('chapters', coalesce((
      select jsonb_agg(case when jsonb_typeof(e) = 'object' then coalesce(
               (select x from jsonb_array_elements(case when jsonb_typeof(cur->'chapters') = 'array' then cur->'chapters' else '[]' end) x
                 where x->>'id' = e->>'id' limit 1), '{}'::jsonb) || e else e end order by n)
      from jsonb_array_elements(inc->'chapters') with ordinality t(e, n)), '[]'::jsonb))
  else coalesce(cur, '{}'::jsonb) || inc end
$$;

-- 作品全体の3者合わせ込み（b＝送り手が元にした版、s＝クラウドの今の版、c＝送られてきた版）
create or replace function noverun_private.merge_work(b jsonb, s jsonb, c jsonb, ver bigint)
returns jsonb language plpgsql immutable as $$
declare
  res jsonb := '{}'::jsonb; k text; v jsonb;
  bm jsonb; sm jsonb; cm jsonb; outm jsonb := '{}'::jsonb; copies jsonb := '{}'::jsonb; ncopy int := 0;
  ob text[]; os text[]; oc text[]; prim text[]; oth text[]; fin text[] := '{}'; id text;
  bx jsonb; sx jsonb; cx jsonb; r record; chs jsonb := '[]'::jsonb;
  mats jsonb := '[]'::jsonb; mb jsonb; ms jsonb; mc jsonb;
begin
  b := coalesce(b, '{}'::jsonb);
  -- 作品の項目（作品名・あらすじ・表紙・作品メモ・まだ知らない項目も含む）
  for k in select key from (select jsonb_object_keys(b) as key union select jsonb_object_keys(s) union select jsonb_object_keys(c)) t loop
    if k in ('chapters', 'materials') then continue; end if;
    if k = 'updated' then v := to_jsonb(greatest(coalesce((s->>'updated')::numeric, 0), coalesce((c->>'updated')::numeric, 0)));
    elsif k = 'created' and s ? 'created' and c ? 'created' then v := to_jsonb(least((s->>'created')::numeric, (c->>'created')::numeric));
    else v := noverun_private.pick3(b->k, s->k, c->k);
    end if;
    if v is not null then res := res || jsonb_build_object(k, v); end if;
  end loop;

  -- サブタイトル（id ごとに合わせ込む）
  select coalesce(jsonb_object_agg(e->>'id', e), '{}'), coalesce(array_agg(e->>'id' order by n), '{}')
    into bm, ob from jsonb_array_elements(case when jsonb_typeof(b->'chapters') = 'array' then b->'chapters' else '[]' end) with ordinality t(e, n) where e->>'id' is not null;
  select coalesce(jsonb_object_agg(e->>'id', e), '{}'), coalesce(array_agg(e->>'id' order by n), '{}')
    into sm, os from jsonb_array_elements(case when jsonb_typeof(s->'chapters') = 'array' then s->'chapters' else '[]' end) with ordinality t(e, n) where e->>'id' is not null;
  select coalesce(jsonb_object_agg(e->>'id', e), '{}'), coalesce(array_agg(e->>'id' order by n), '{}')
    into cm, oc from jsonb_array_elements(case when jsonb_typeof(c->'chapters') = 'array' then c->'chapters' else '[]' end) with ordinality t(e, n) where e->>'id' is not null;
  for id in select distinct x from unnest(ob || os || oc) x loop
    bx := bm->id; sx := sm->id; cx := cm->id;
    if bx is not null and sx is null and cx is null then continue;                 -- 両方で削除
    elsif bx is not null and sx is null then if cx = bx then continue; end if; outm := outm || jsonb_build_object(id, cx); -- クラウドで削除・こちらは未変更なら削除、変更していれば残す
    elsif bx is not null and cx is null then if sx = bx then continue; end if; outm := outm || jsonb_build_object(id, sx);
    elsif sx is not null and cx is not null then
      select * into r from noverun_private.merge_chapter(bx, sx, cx, ver);
      outm := outm || jsonb_build_object(id, r.merged);
      if r.copy is not null then copies := copies || jsonb_build_object(id, r.copy); ncopy := ncopy + 1; end if;
    else outm := outm || jsonb_build_object(id, coalesce(sx, cx));                -- 片方で追加
    end if;
  end loop;
  -- 並び順：並べ替えた側の順番を使い、残りを後ろに足す
  -- （元からあったサブタイトル同士の順番が変わっているかで判断。追加・削除だけなら並べ替えではない）
  if array(select x from unnest(oc) with ordinality u(x, i) where x = any(ob) and x = any(os) order by i)
     = array(select x from unnest(ob) with ordinality u(x, i) where x = any(oc) and x = any(os) order by i)
  then prim := os; oth := oc; else prim := oc; oth := os; end if;
  foreach id in array prim || oth || ob loop
    if outm ? id and not id = any(fin) then fin := fin || id; end if;
  end loop;
  foreach id in array fin loop
    chs := chs || jsonb_build_array(outm->id);
    if copies ? id then chs := chs || jsonb_build_array(copies->id); end if;
  end loop;
  if b ? 'chapters' or s ? 'chapters' or c ? 'chapters' then res := res || jsonb_build_object('chapters', chs); end if;

  -- 設定資料（追加・削除を id ごとに合わせ込む）
  select coalesce(jsonb_object_agg(e->>'id', e), '{}') into mb from jsonb_array_elements(case when jsonb_typeof(b->'materials') = 'array' then b->'materials' else '[]' end) e where e->>'id' is not null;
  select coalesce(jsonb_object_agg(e->>'id', e), '{}') into ms from jsonb_array_elements(case when jsonb_typeof(s->'materials') = 'array' then s->'materials' else '[]' end) e where e->>'id' is not null;
  select coalesce(jsonb_object_agg(e->>'id', e), '{}') into mc from jsonb_array_elements(case when jsonb_typeof(c->'materials') = 'array' then c->'materials' else '[]' end) e where e->>'id' is not null;
  for r in select e, n, 0 as side from jsonb_array_elements(case when jsonb_typeof(s->'materials') = 'array' then s->'materials' else '[]' end) with ordinality t(e, n)
           union all
           select e, n, 1 from jsonb_array_elements(case when jsonb_typeof(c->'materials') = 'array' then c->'materials' else '[]' end) with ordinality t(e, n)
           order by side, n loop
    id := r.e->>'id';
    if id is null or mats @> jsonb_build_array(jsonb_build_object('id', id)) then continue; end if;
    if mb ? id and not (ms ? id and mc ? id) then continue; end if;   -- どちらかで削除された
    mats := mats || jsonb_build_array(coalesce(mc->id, ms->id));
  end loop;
  if b ? 'materials' or s ? 'materials' or c ? 'materials' then res := res || jsonb_build_object('materials', mats); end if;

  return jsonb_build_object('data', res, 'copies', ncopy);
end $$;

-- ---------- 3. 両アプリが呼ぶ関数 ----------
-- save_work：作品を保存する。
--   p_base_ver  … 送り手の手元の版が元にしたクラウドの版（新規は null）
--   p_base_kind … 'saved'（ふつう）／'sent'（直前の送信で合わせ込みになり、その間にも編集していた場合）
-- 戻り値 status:
--   'saved'    … そのまま保存した（ver を手元の版として覚える）
--   'merged'   … 他の端末の変更と合わせ込んだ（data を手元に反映する。copies＝「（別の端末の版）」を作った数）
--   'conflict' … 合わせ込みの基準が見つからない（data・ver はクラウドの今の版。従来どおり手元の版をコピーとして残す）
create or replace function public.save_work(p_id text, p_base_ver bigint, p_data jsonb, p_base_kind text default 'saved')
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  cur public.novel_works%rowtype;
  v bigint;
  base jsonb;
  m jsonb;
  now_ms bigint := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if me is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  if p_id is null or p_id !~ '^[A-Za-z0-9_-]{1,64}$' or jsonb_typeof(p_data) is distinct from 'object' or p_base_kind not in ('saved', 'sent') then
    raise exception 'invalid arguments' using errcode = '22023';
  end if;
  select * into cur from public.novel_works where id = p_id for update;
  if not found then
    v := now_ms;
    insert into public.novel_works (id, user_id, data, updated_at, deleted) values (p_id, me, p_data, v, false);
    insert into public.novel_work_history (work_id, user_id, ver, kind, data) values (p_id, me, v, 'saved', p_data);
    return jsonb_build_object('status', 'saved', 'ver', v);
  end if;
  if cur.user_id <> me then raise exception 'forbidden' using errcode = '42501'; end if;
  v := greatest(now_ms, cur.updated_at + 1);
  if not cur.deleted then p_data := noverun_private.fill_missing(cur.data, p_data); end if;

  if cur.deleted or (p_base_kind = 'saved' and p_base_ver is not distinct from cur.updated_at) then
    -- 他の端末の変更なし（または他の端末で削除済み → この版で復活）
    update public.novel_works set data = p_data, updated_at = v, deleted = false where id = p_id;
    insert into public.novel_work_history (work_id, user_id, ver, kind, data) values (p_id, me, v, 'saved', p_data);
    m := jsonb_build_object('status', 'saved', 'ver', v);
  else
    if p_base_ver is not null then
      select h.data into base from public.novel_work_history h
       where h.user_id = me and h.work_id = p_id and h.ver = p_base_ver and h.kind = p_base_kind
       order by h.id desc limit 1;
    end if;
    if base is null then
      return jsonb_build_object('status', 'conflict', 'ver', cur.updated_at, 'data', cur.data);
    end if;
    m := noverun_private.merge_work(base, cur.data, p_data, v);
    update public.novel_works set data = m->'data', updated_at = v, deleted = false where id = p_id;
    insert into public.novel_work_history (work_id, user_id, ver, kind, data) values (p_id, me, v, 'sent', p_data), (p_id, me, v, 'saved', m->'data');
    m := jsonb_build_object('status', 'merged', 'ver', v, 'data', m->'data', 'copies', m->'copies');
  end if;
  -- 履歴は作品ごとに新しい40件まで
  delete from public.novel_work_history h
   where h.user_id = me and h.work_id = p_id
     and h.id < (select min(x.id) from (select id from public.novel_work_history
                  where user_id = me and work_id = p_id order by id desc limit 40) x);
  return m;
end $$;

-- delete_work：作品を削除する（他の端末で先に変更されていたら削除しない）
-- 戻り値 status: 'deleted'（削除した／もう削除済み・存在しない）／'changed'（他の端末で変更あり。次の同期で戻ってくる）
create or replace function public.delete_work(p_id text, p_base_ver bigint)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  cur public.novel_works%rowtype;
  v bigint;
begin
  if me is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  select * into cur from public.novel_works where id = p_id for update;
  if not found or cur.deleted then return jsonb_build_object('status', 'deleted'); end if;
  if cur.user_id <> me then raise exception 'forbidden' using errcode = '42501'; end if;
  if cur.updated_at is distinct from p_base_ver then return jsonb_build_object('status', 'changed'); end if;
  v := greatest(floor(extract(epoch from clock_timestamp()) * 1000)::bigint, cur.updated_at + 1);
  insert into public.novel_work_history (work_id, user_id, ver, kind, data) values (p_id, me, cur.updated_at, 'deleted', cur.data); -- 削除前の中身を残す
  update public.novel_works set data = '{}'::jsonb, deleted = true, updated_at = v where id = p_id;
  return jsonb_build_object('status', 'deleted', 'ver', v);
end $$;

revoke all on function public.save_work(text, bigint, jsonb, text) from public, anon;
revoke all on function public.delete_work(text, bigint) from public, anon;
grant execute on function public.save_work(text, bigint, jsonb, text) to authenticated;
grant execute on function public.delete_work(text, bigint) to authenticated;
revoke all on all functions in schema noverun_private from public, anon, authenticated;
```

---

## SQL ②：supabase-storage-setup.sql（設定資料のPDF置き場。作成済みなら不要）
```sql
-- 【Claude発行／対象: 共有DB ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】
-- のべるん：設定資料（PDF）のクラウド保存先
-- Supabase ダッシュボード → SQL Editor に貼り付けて「Run」を押してください（1回だけ）。

-- 非公開のファイル置き場（1ファイル50MBまで・PDFのみ）
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('novel-materials', 'novel-materials', false, 52428800, array['application/pdf'])
on conflict (id) do nothing;

-- ログインした本人のフォルダ（ユーザーIDの名前のフォルダ）だけを読み書きできるようにする
drop policy if exists "novel_materials_select_own" on storage.objects;
drop policy if exists "novel_materials_insert_own" on storage.objects;
drop policy if exists "novel_materials_update_own" on storage.objects;
drop policy if exists "novel_materials_delete_own" on storage.objects;

create policy "novel_materials_select_own" on storage.objects
  for select to authenticated
  using (bucket_id = 'novel-materials' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "novel_materials_insert_own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'novel-materials' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "novel_materials_update_own" on storage.objects
  for update to authenticated
  using (bucket_id = 'novel-materials' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'novel-materials' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "novel_materials_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'novel-materials' and (storage.foldername(name))[1] = auth.uid()::text);
```
