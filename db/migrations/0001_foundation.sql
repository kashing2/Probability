-- KODE SCOUT foundation: identity, tenancy, jobs, audit.
create extension if not exists postgis;
create extension if not exists pg_trgm;

-- The application switches to this role inside every tenant transaction, so row-level
-- security applies even though the login role owns the tables.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'scout_app') then create role scout_app nologin; end if;
end $$;
do $$ begin execute format('grant scout_app to %I', current_user); end $$;
grant usage on schema public to scout_app;

create function app_org() returns uuid language sql stable as $$ select nullif(current_setting('app.org_id', true), '')::uuid $$;
create function app_user() returns uuid language sql stable as $$ select nullif(current_setting('app.user_id', true), '')::uuid $$;
create function touch() returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end $$;

create table organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 120),
  country text not null default 'MY',
  currency text not null default 'MYR',
  timezone text not null default 'Asia/Kuala_Lumpur',
  settings jsonb not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger t before update on organizations for each row execute function touch();

create table users (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  name text not null,
  password_hash text not null,
  created_at timestamptz not null default now(),
  last_login_at timestamptz
);
create unique index users_email on users (lower(email));

create table memberships (
  org_id uuid not null references organizations on delete cascade,
  user_id uuid not null references users on delete cascade,
  role text not null check (role in ('owner','admin','manager','sales','viewer')),
  created_at timestamptz not null default now(),
  primary key (org_id, user_id)
);
create index on memberships (user_id);

create table sessions (
  token_hash text primary key,
  user_id uuid not null references users on delete cascade,
  org_id uuid not null references organizations on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  ip text,
  user_agent text
);
create index on sessions (user_id);

create table invites (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  email text not null,
  role text not null check (role in ('admin','manager','sales','viewer')),
  token_hash text not null unique,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  accepted_at timestamptz
);

create table audit_logs (
  id bigint generated always as identity primary key,
  org_id uuid not null references organizations on delete cascade,
  user_id uuid references users on delete set null,
  action text not null,
  entity text,
  entity_id text,
  meta jsonb not null default '{}',
  at timestamptz not null default now()
);
create index on audit_logs (org_id, at desc);

create table rate_limits (key text not null, bucket bigint not null, count int not null default 0, primary key (key, bucket));

-- Background work. Claimed with FOR UPDATE SKIP LOCKED by the worker.
create table schedules (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  name text not null,
  cron text not null,
  timezone text not null default 'Asia/Kuala_Lumpur',
  config jsonb not null default '{}',
  enabled boolean not null default true,
  next_run_at timestamptz,
  last_run_at timestamptz,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (org_id, id)
);
create trigger t before update on schedules for each row execute function touch();

create table jobs (
  id uuid primary key default gen_random_uuid(),
  org_id uuid references organizations on delete cascade,
  kind text not null,
  payload jsonb not null default '{}',
  status text not null default 'queued' check (status in ('queued','running','succeeded','failed','cancelled')),
  priority int not null default 0,
  attempts int not null default 0,
  max_attempts int not null default 3,
  run_after timestamptz not null default now(),
  dedupe_key text,
  progress jsonb not null default '{}',
  result jsonb,
  error text,
  cancel_requested boolean not null default false,
  schedule_id uuid references schedules on delete set null,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  heartbeat_at timestamptz,
  finished_at timestamptz
);
create index jobs_ready on jobs (priority desc, run_after) where status = 'queued';
create index on jobs (org_id, created_at desc);
create unique index jobs_dedupe on jobs (coalesce(org_id, '00000000-0000-0000-0000-000000000000'::uuid), dedupe_key) where status in ('queued','running') and dedupe_key is not null;

-- Metered usage of paid or quota-bound services.
create table usage_events (
  id bigint generated always as identity primary key,
  org_id uuid not null references organizations on delete cascade,
  user_id uuid references users on delete set null,
  provider text not null,
  operation text not null,
  model text,
  units jsonb not null default '{}',
  cost_usd numeric(12,6) not null default 0,
  at timestamptz not null default now()
);
create index on usage_events (org_id, at desc);
