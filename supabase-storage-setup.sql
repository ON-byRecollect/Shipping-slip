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
