-- Shared, non-tenant reference data built from open datasets.
create table dataset_syncs (
  id bigint generated always as identity primary key,
  dataset text not null, country text not null, release text not null,
  status text not null default 'running' check (status in ('running','succeeded','failed')),
  rows int not null default 0, error text,
  started_at timestamptz not null default now(), finished_at timestamptz
);

create table geo_divisions (
  id text primary key,
  country text not null,
  subtype text not null,             -- country, region (state), county (district), locality, neighborhood ...
  name text not null,
  name_en text, name_ms text, name_zh text,
  aliases text[] not null default '{}', -- lower-cased, normalised search names
  state text,                        -- ISO 3166-2, e.g. MY-08
  population bigint,
  center geometry(Point, 4326) not null,
  geom geometry(MultiPolygon, 4326)  -- null when the source has a point only
);
create index on geo_divisions using gin (aliases);
create index on geo_divisions using gist (geom);
create index on geo_divisions using gist (center);
create index on geo_divisions (country, subtype);

create table geo_roads (id text primary key, class text not null, name text, ref text, geom geometry(LineString, 4326) not null);
create index on geo_roads using gist (geom);

-- Business listings from the Overture Maps places theme. Never edited, replaced per release.
create table open_places (
  id text primary key,
  country text not null,
  name text not null,
  name_norm text not null,
  category text,
  top_category text,
  websites text[] not null default '{}',
  emails text[] not null default '{}',
  phones text[] not null default '{}',
  socials text[] not null default '{}',
  brand text,
  address text, locality text, postcode text,
  state text, district text,
  confidence real not null,
  operating_status text,
  presence text not null check (presence in ('website','social_only','none')),
  sources jsonb not null default '[]',
  source_updated_at timestamptz,
  release text not null,
  geom geometry(Point, 4326) not null
);
create index open_places_geom on open_places using gist (geom);
create index open_places_cat on open_places (category, state);
create index open_places_name on open_places using gin (name_norm gin_trgm_ops);

-- Pre-aggregated density for low zoom map tiles.
create table open_place_cells (
  zoom smallint not null, top_category text not null, presence text not null, n int not null,
  geom geometry(Point, 4326) not null
);
create index on open_place_cells using gist (geom);
create index on open_place_cells (zoom);

grant select on dataset_syncs, geo_divisions, geo_roads, open_places, open_place_cells to scout_app;
