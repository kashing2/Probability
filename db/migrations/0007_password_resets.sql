-- One-time links to choose a new password. An administrator passes them on; nothing is emailed. Only the hash is stored.
-- There is no grant to scout_app, so tenant queries cannot read or create them.
create table password_resets (
  token_hash text primary key,
  user_id uuid not null references users on delete cascade,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index on password_resets (user_id);
revoke all on password_resets from scout_app;
