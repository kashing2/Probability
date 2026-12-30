-- Tenant business data.
create table businesses (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  name text not null check (length(name) between 1 and 300),
  trading_name text,
  name_norm text not null,
  industry text,                      -- KODE Scout industry id, see src/lib/taxonomy.ts
  category text,                      -- source category
  country text not null default 'MY',
  state text, city text, district text, postcode text, address text,
  geom geometry(Point, 4326),
  website_url text, website_domain text,
  email text, phone text, phone_norm text, whatsapp_url text,
  socials jsonb not null default '[]',        -- [{network,url}]
  rating numeric(2,1), review_count int, opening_hours text,
  website_status text not null default 'unknown' check (website_status in ('verified','not_found','unavailable','inaccessible','unknown')),
  website_checks jsonb not null default '[]', -- what was done to reach website_status: [{check,result,detail,at}]
  website_checked_at timestamptz,
  digital_maturity int check (digital_maturity between 0 and 100),
  opportunity_score int check (opportunity_score between 0 and 100),
  score_confidence int check (score_confidence between 0 and 100),
  score_breakdown jsonb,
  scored_at timestamptz,
  recommended_services text[] not null default '{}',
  scope_low int, scope_high int,      -- MYR, from the KODE Studio price catalogue
  stage text not null default 'discovered' check (stage in ('discovered','qualified','review','contacted','replied','interested','meeting','proposal','negotiation','won','lost','later','dnc')),
  stage_changed_at timestamptz not null default now(),
  board_position double precision not null default 0,
  lost_reason text,
  assigned_to uuid references users on delete set null,
  tags text[] not null default '{}',
  do_not_contact boolean not null default false,
  dnc_reason text,
  acquisition_source text not null default 'manual', -- provider id that first produced the record
  is_sample boolean not null default false,
  source_confidence real,
  discovered_at timestamptz not null default now(),
  verified_at timestamptz,            -- last time a person or a check confirmed the record
  retain_until timestamptz,           -- null = no retention limit from the source
  merged_into uuid,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (org_id, id)
);
create trigger t before update on businesses for each row execute function touch();
create index on businesses (org_id, stage, board_position) where merged_into is null;
create index on businesses (org_id, opportunity_score desc nulls last) where merged_into is null;
create index on businesses (org_id, website_domain);
create index on businesses (org_id, phone_norm);
create index on businesses using gin (name_norm gin_trgm_ops);
create index on businesses using gist (geom);
create index on businesses using gin (tags);

-- Provenance: one row per provider record that contributed to a business.
create table business_sources (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null,
  business_id uuid not null,
  provider text not null,
  external_id text,
  source_url text,
  license text,
  attribution text,
  fields jsonb not null default '{}',
  retrieved_at timestamptz not null default now(),
  expires_at timestamptz,
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create unique index on business_sources (org_id, provider, external_id) where external_id is not null;
create index on business_sources (business_id);

create table duplicate_candidates (
  org_id uuid not null,
  a_id uuid not null, b_id uuid not null,
  score real not null, reasons text[] not null,
  status text not null default 'open' check (status in ('open','merged','branch','distinct')),
  resolved_by uuid references users on delete set null, resolved_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (org_id, a_id, b_id), check (a_id < b_id),
  foreign key (org_id, a_id) references businesses (org_id, id) on delete cascade,
  foreign key (org_id, b_id) references businesses (org_id, id) on delete cascade
);

create table site_analyses (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null,
  business_id uuid not null,
  url text not null, final_url text,
  status text not null default 'queued' check (status in ('queued','running','done','failed')),
  site_status text check (site_status in ('verified','not_found','unavailable','inaccessible','unknown')),
  scores jsonb not null default '{}',     -- {mobile: 0-100, performance: ..., overall}
  findings jsonb not null default '[]',   -- Finding[]
  metrics jsonb not null default '{}',
  detected jsonb not null default '{}',   -- technologies, contacts, booking, languages
  error text,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(), finished_at timestamptz,
  unique (org_id, id),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create index on site_analyses (org_id, business_id, created_at desc);

create table concepts (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null,
  business_id uuid not null,
  title text not null,
  direction text not null,                -- visual direction id
  language text not null default 'en' check (language in ('en','zh','ms')),
  content jsonb not null,                 -- ConceptContent
  engine text not null default 'rules',
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (org_id, id),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create trigger t before update on concepts for each row execute function touch();
create index on concepts (org_id, business_id);

create table concept_links (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null,
  concept_id uuid not null,
  token_hash text not null unique,
  label text,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  views int not null default 0, last_viewed_at timestamptz,
  created_by uuid references users on delete set null, created_at timestamptz not null default now(),
  foreign key (org_id, concept_id) references concepts (org_id, id) on delete cascade
);

-- Everything kept in object storage: screenshots, attachments, exports.
create table files (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  business_id uuid, analysis_id uuid, concept_id uuid, portfolio_id uuid,
  kind text not null check (kind in ('screenshot','attachment','export','portfolio')),
  label text,                             -- viewport name for screenshots
  name text not null, mime text not null, size int not null, width int, height int,
  storage_key text not null unique,
  created_by uuid references users on delete set null, created_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade,
  foreign key (org_id, analysis_id) references site_analyses (org_id, id) on delete cascade,
  foreign key (org_id, concept_id) references concepts (org_id, id) on delete cascade
);
create index on files (org_id, business_id);
create index on files (analysis_id);
create index on files (concept_id);

create table analyst_reports (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null, business_id uuid not null,
  engine text not null, model text,
  content jsonb not null, evidence jsonb not null,
  created_by uuid references users on delete set null, created_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create index on analyst_reports (org_id, business_id, created_at desc);

create table message_drafts (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null, business_id uuid not null,
  channel text not null check (channel in ('whatsapp','email','instagram','facebook','phone','visit')),
  language text not null check (language in ('en','zh','ms','manglish')),
  tone text not null check (tone in ('professional','friendly','casual','premium','direct','consultative')),
  subject text, body text not null,
  evidence jsonb not null default '[]',
  engine text not null default 'rules', model text,
  status text not null default 'draft' check (status in ('draft','approved','sent','discarded')),
  approved_by uuid references users on delete set null, approved_at timestamptz, sent_at timestamptz,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create trigger t before update on message_drafts for each row execute function touch();
create index on message_drafts (org_id, business_id, created_at desc);

create table suppressions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  kind text not null check (kind in ('phone','email','domain')),
  value text not null, reason text,
  created_by uuid references users on delete set null, created_at timestamptz not null default now(),
  unique (org_id, kind, value)
);

create table deals (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null, business_id uuid not null,
  title text not null, service text,
  value numeric(12,2) not null check (value >= 0),
  status text not null default 'open' check (status in ('open','won','lost')),
  expected_close date, closed_at timestamptz, lost_reason text,
  owner_id uuid references users on delete set null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create trigger t before update on deals for each row execute function touch();
create index on deals (org_id, status);
create index on deals (business_id);

-- One timeline per business. Contact metrics are computed from here.
create table activities (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null, business_id uuid not null,
  type text not null check (type in ('note','call','whatsapp','email','instagram','facebook','meeting','visit','stage','system')),
  direction text check (direction in ('out','in')),
  outcome text, body text,
  meta jsonb not null default '{}',         -- stage: {from,to}
  user_id uuid references users on delete set null,
  at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create index on activities (org_id, business_id, at desc);
create index on activities (org_id, type, at);

create table follow_ups (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null, business_id uuid not null,
  kind text not null default 'call' check (kind in ('call','whatsapp','email','meeting','visit','task')),
  title text not null, due_at timestamptz not null,
  assigned_to uuid references users on delete set null,
  done_at timestamptz, outcome text,
  created_by uuid references users on delete set null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (org_id, business_id) references businesses (org_id, id) on delete cascade
);
create trigger t before update on follow_ups for each row execute function touch();
create index on follow_ups (org_id, due_at) where done_at is null;

create table saved_searches (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  name text not null, kind text not null default 'search' check (kind in ('search','territory','view')),
  criteria jsonb not null,
  created_by uuid references users on delete set null, created_at timestamptz not null default now()
);

create table portfolio_projects (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  name text not null, url text,
  industries text[] not null default '{}', services text[] not null default '{}', technology text[] not null default '{}',
  description text not null default '',
  case_study text, case_study_approved boolean not null default false,
  verified_results text,
  permission text not null default 'unconfirmed' check (permission in ('unconfirmed','granted','own_project','declined')),
  position int not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (org_id, id)
);
create trigger t before update on portfolio_projects for each row execute function touch();
alter table files add foreign key (org_id, portfolio_id) references portfolio_projects (org_id, id) on delete cascade;

create table imports (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  filename text not null, total int not null, created int not null, updated int not null, skipped int not null,
  errors jsonb not null default '[]', mapping jsonb not null default '{}',
  created_by uuid references users on delete set null, created_at timestamptz not null default now()
);

create table daily_reports (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references organizations on delete cascade,
  schedule_id uuid references schedules on delete set null,
  day date not null, content jsonb not null, created_at timestamptz not null default now()
);
create index on daily_reports (org_id, created_at desc);

-- Row-level security. Every tenant table is limited to the organisation set for the transaction.
do $$ declare t text; begin
  foreach t in array array['businesses','business_sources','duplicate_candidates','site_analyses','concepts','concept_links','files',
    'analyst_reports','message_drafts','suppressions','deals','activities','follow_ups','saved_searches','portfolio_projects','imports',
    'daily_reports','schedules','jobs','usage_events','audit_logs','invites','memberships'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy tenant on %I using (org_id = app_org()) with check (org_id = app_org())', t);
    execute format('grant select, insert, update, delete on %I to scout_app', t);
  end loop;
end $$;
revoke update, delete on audit_logs from scout_app;
alter table organizations enable row level security;
create policy tenant on organizations using (id = app_org()) with check (id = app_org());
grant select, update on organizations to scout_app;
-- Colleagues only; password hashes are never readable by the application role.
alter table users enable row level security;
create policy colleagues on users for select using (exists (select 1 from memberships m where m.user_id = users.id and m.org_id = app_org()));
grant select (id, email, name, created_at, last_login_at) on users to scout_app;
grant usage on all sequences in schema public to scout_app;
