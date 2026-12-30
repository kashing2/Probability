-- One row per running worker. Lets the interface say when background work cannot run.
create table worker_heartbeats (id text primary key, started_at timestamptz not null default now(), seen_at timestamptz not null default now());
