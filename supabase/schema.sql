-- 斩言 Supabase 数据表。在 Supabase 控制台 › SQL Editor 中整段执行即可（可重复执行）。
--
-- 设计：所有需要同步的实体共用一张表 sync_records，按 (user_id, entity, record_key) 唯一。
--   entity 取值：word_progress（单词进度）/ daily_record（打卡与时长）/ notebook（生词本与自建词书）/
--               speech_record（口语测评记录）
--   data：业务 JSON（与 App 本地存储的结构一致）
--   updated_at：客户端修改时间，冲突时「最新者为准」
--   server_updated_at：服务端写入时间，客户端据此增量拉取（不受设备时钟误差影响）
--   is_deleted：软删除，删除也会同步到其它设备

create table if not exists public.sync_records (
  user_id           uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  entity            text        not null,
  record_key        text        not null,
  data              jsonb       not null default '{}'::jsonb,
  updated_at        timestamptz not null,
  is_deleted        boolean     not null default false,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, entity, record_key)
);

create index if not exists sync_records_pull_idx
  on public.sync_records (user_id, server_updated_at);

-- 触发器：写入服务端时间；拒绝用更旧的 updated_at 覆盖更新的数据（服务端兜底「最新者为准」）
create or replace function public.sync_records_guard()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'UPDATE' and new.updated_at < old.updated_at then
    return old;  -- 保留云端较新的版本，客户端下次拉取时会拿到它
  end if;
  new.server_updated_at := clock_timestamp();
  return new;
end;
$$;

drop trigger if exists sync_records_guard on public.sync_records;
create trigger sync_records_guard
  before insert or update on public.sync_records
  for each row execute function public.sync_records_guard();

-- 行级安全：每个用户只能读写自己的数据
alter table public.sync_records enable row level security;

drop policy if exists "own rows" on public.sync_records;
create policy "own rows" on public.sync_records
  for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
