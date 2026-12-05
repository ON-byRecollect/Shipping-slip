-- 【Claude発行／対象: 共有DB ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】
-- のべるん：作品テーブルへの直接の書き込みを止める（データ契約書 v1 §7「書いてよい経路は save_work / delete_work だけ」）
-- スマホ版・PC版の両方が save_work / delete_work に切り替わったことを確認してから、最後に1回だけ実行する。
-- 読み取り（一覧・取得）はこれまでどおり。元に戻すときは supabase-setup.sql をもう一度実行する。

drop policy if exists "novel_works_insert_own" on public.novel_works;
drop policy if exists "novel_works_update_own" on public.novel_works;
drop policy if exists "novel_works_delete_own" on public.novel_works;
revoke insert, update, delete on public.novel_works from authenticated;
grant select on public.novel_works to authenticated;
