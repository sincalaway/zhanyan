-- 斩言 Supabase 数据表（第一阶段：口语测评记录；其余实体在第二阶段云同步时补充）
-- 在 Supabase 控制台 › SQL Editor 中执行。

create table if not exists public.speech_evaluation_records (
  id              text primary key,
  user_id         uuid not null references auth.users (id) on delete cascade,
  reference       text not null,
  accent          text not null default 'us',
  overall         int  not null,
  accuracy        int  not null,
  fluency         int  not null,
  completeness    int  not null,
  recognized_text text not null default '',
  mode            text not null default 'online',
  engine          text not null default 'local-text',
  weak_tokens     jsonb not null default '[]',
  duration_ms     int  not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  synced_at       timestamptz,
  is_deleted      boolean not null default false
);

create index if not exists speech_records_user_updated
  on public.speech_evaluation_records (user_id, updated_at);

-- 行级安全：每个用户只能读写自己的数据
alter table public.speech_evaluation_records enable row level security;

create policy "own rows" on public.speech_evaluation_records
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
