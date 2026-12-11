-- 【Claude発行／対象: 共有DB ／ 分類: 共有 ／ 契約書: v1 ／ 承認済み】
-- のべるん：作品履歴の古い行を削除する関数（データ契約書 v1 §5-2・2026-12-11 改訂）
-- 削除できるのは「本人の履歴のうち、各作品の新しい40件を超えた古い行」だけ。
-- 件数（40）は関数の中に固定し、呼び出し側からは変えられない。表そのものへの削除権限は付けない。
-- Supabase ダッシュボード → SQL Editor に貼り付けて「Run」を押す（何度実行しても安全）。

-- prune_work_history：古い履歴を削除する
--   p_dry_run … true なら削除せず、削除対象の件数だけ返す（確認用）
-- 戻り値: { "status": "ok", "deleted": 削除した件数（dry_run なら対象件数）, "dry_run": true|false, "keep": 40 }
create or replace function public.prune_work_history(p_dry_run boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  n int;
begin
  if me is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  if p_dry_run then
    select count(*) into n from (
      select row_number() over (partition by work_id order by id desc) as rn
      from public.novel_work_history where user_id = me
    ) t where t.rn > 40;
  else
    delete from public.novel_work_history h
     using (select id, row_number() over (partition by work_id order by id desc) as rn
              from public.novel_work_history where user_id = me) r
     where h.id = r.id and r.rn > 40 and h.user_id = me;
    get diagnostics n = row_count;
  end if;
  return jsonb_build_object('status', 'ok', 'deleted', n, 'dry_run', p_dry_run, 'keep', 40);
end $$;

revoke all on function public.prune_work_history(boolean) from public, anon;
grant execute on function public.prune_work_history(boolean) to authenticated;
