-- Precomputed layers for the Business Map. Derived from geo_divisions, geo_roads and open_places, so they can be
-- rebuilt at any time with the map_build_* functions below. Coordinates are Web Mercator, as in the tiles.
-- A tier is the highest zoom its simplification is meant for: 5, 7, 9, 11, and 14 for full detail.

create table map_land (tier smallint not null, own boolean not null, geom geometry(Polygon, 3857) not null) partition by list (tier);
create table map_lines (tier smallint not null, kind text not null, geom geometry(LineString, 3857) not null) partition by list (tier);
create table map_roads (tier smallint not null, class text not null, name text, ref text, geom geometry(LineString, 3857) not null) partition by list (tier);
-- Listings counted per grid cell. category '*' is the total over all categories. The point is one of the listings, not
-- the cell's centre: averages line up in a visible grid, real positions follow the streets.
create table map_cells (
  tier smallint not null, cx int not null, cy int not null, category text not null, presence text not null, n int not null,
  geom geometry(Point, 3857) not null
) partition by list (tier);
create table map_labels (kind text not null, name text not null, minz smallint not null, rank real not null, geom geometry(Point, 3857) not null);

-- Partitions rather than an index on tier: a low zoom tile covers everything, and must not visit the detailed rows.
do $$ declare t text; z int; begin
  foreach t in array array['map_land', 'map_lines', 'map_roads', 'map_cells'] loop
    foreach z in array array[5, 7, 9, 11, 14] loop
      execute format('create table %I partition of %I for values in (%s)', t || '_' || z, t, z);
    end loop;
    execute format('create index %I on %I using gist (geom)', t || '_geom', t);
  end loop;
end $$;
create index on map_cells (category, tier);
create index on map_labels using gist (geom);

/* Half a pixel at the tier's highest zoom: finer detail cannot be seen. */
create function map_tolerance(tier int) returns float8 language sql immutable as $$
  select case tier when 5 then 1300 when 7 then 320 when 9 then 80 when 11 then 20 else 3 end::float8 $$;

create function map_build_divisions() returns void language plpgsql as $$
declare z int;
begin
  truncate map_land, map_lines;
  -- Districts tile the country, except in the states that have none.
  create temp table cover on commit drop as
    select c.state, st_transform(c.geom, 3857) as geom from geo_divisions c
    where c.geom is not null and (c.subtype = 'county' or (c.subtype = 'region'
      and not exists (select 1 from geo_divisions d where d.subtype = 'county' and d.country = c.country and d.state = c.state)));
  create temp table abroad on commit drop as
    select st_transform(geom, 3857) as geom from geo_divisions c
    where subtype = 'country' and geom is not null and not exists (select 1 from geo_divisions r where r.country = c.country and r.subtype = 'region');
  foreach z in array array[5, 7, 9, 11, 14] loop
    -- Simplifying the districts together keeps shared borders shared, so there are no slivers between them.
    create temp table s on commit drop as select state, st_setsrid(st_coveragesimplify(geom, map_tolerance(z)) over (), 3857) as geom from cover;
    create temp table st on commit drop as select state, st_union(geom) as geom from s group by state;
    create temp table whole on commit drop as select st_union(geom) as geom from st;
    insert into map_land select z, true, (st_dump(st_subdivide(geom, 200))).geom from whole where geom is not null;
    -- Neighbours are simplified on their own, so they are widened a little to reach under our border.
    insert into map_land select z, false, d.geom from abroad,
      lateral st_subdivide(st_collectionextract(st_makevalid(st_buffer(st_simplify(geom, map_tolerance(z)), map_tolerance(z), 'quad_segs=1')), 3), 200) q(geom), lateral st_dump(q.geom) d;
    create temp table edge on commit drop as select st_boundary(geom) as geom from whole;
    create temp table statelines on commit drop as
      select st_difference((select st_unaryunion(st_collect(st_boundary(geom))) from st), (select geom from edge)) as geom;
    create temp table near on commit drop as select st_union(st_buffer(st_simplify(a.geom, 300), 700, 'quad_segs=2')) as geom from abroad a;
    insert into map_lines
      select z, kind, p.geom from (
        select 'state' as kind, geom from statelines
        union all select 'district', st_difference(st_difference((select st_unaryunion(st_collect(st_boundary(geom))) from s), (select geom from edge)), (select geom from statelines))
        union all select 'border', st_intersection(e.geom, n.geom) from edge e, near n
        union all select 'coast', case when n.geom is null then e.geom else st_difference(e.geom, n.geom) end from edge e, near n
      ) q, lateral st_dump(st_linemerge(st_collectionextract(q.geom, 2))) d, lateral st_subdivide(d.geom, 200) p(geom)
      where st_geometrytype(p.geom) = 'ST_LineString';
    drop table s, st, whole, edge, statelines, near;
  end loop;
  drop table cover, abroad;
  perform map_build_labels();
end $$;

create function map_build_roads() returns void language plpgsql as $$
declare z int;
begin
  truncate map_roads;
  foreach z in array array[5, 7, 9, 11, 14] loop
    -- Segments are joined first. Simplifying thousands of short pieces would leave their ends where they are.
    insert into map_roads
      select z, class, name, ref, st_simplify(p.geom, map_tolerance(z), true) from (
        select class, case when z = 14 then name end as name, ref, st_linemerge(st_collect(st_transform(geom, 3857))) as geom
        from geo_roads
        where class = any(case z when 5 then '{motorway}' when 7 then '{motorway,trunk}' when 9 then '{motorway,trunk,primary}' else '{motorway,trunk,primary,secondary}' end::text[])
        group by 1, 2, 3, case when z >= 11 then st_geohash(st_startpoint(geom), 4) end
      ) q, lateral st_dump(q.geom) d, lateral st_subdivide(d.geom, 250) p(geom)
      where st_length(d.geom) > map_tolerance(z) * 4;
  end loop;
end $$;

/* Cells are 1/128 of a tile (4 px) at the tier's highest zoom, and 1/64 at tier 11. Each coarser grid nests in tier 11's. */
create function map_build_places() returns void language plpgsql as $$
declare z int; k int; size float8 := 40075016.68557849 / (1 << 11) / 64;
begin
  truncate map_cells;
  -- Building the index once at the end is several times faster than filling it row by row.
  drop index if exists map_cells_geom;
  insert into map_cells
    select 11, floor(st_x(g) / size)::int, floor(st_y(g) / size)::int, coalesce(category, ''), presence, count(*), (array_agg(g))[1]
    from (select category, presence, st_transform(geom, 3857) as g from open_places) p group by 2, 3, 4, 5;
  foreach z in array array[11, 9, 7, 5] loop
    k := case z when 11 then 1 when 9 then 2 when 7 then 8 else 32 end;
    insert into map_cells
      select z, x, y, coalesce(c, '*'), presence, sum(n), (array_agg(geom order by n desc))[1]
      from (select floor(cx / k::float8)::int as x, floor(cy / k::float8)::int as y, category as c, presence, n, geom from map_cells where tier = 11 and category <> '*') q
      group by grouping sets ((x, y, presence, c), (x, y, presence)) having z < 11 or grouping(c) = 1;
  end loop;
  create index map_cells_geom on map_cells using gist (geom);
  analyze map_cells;
  perform map_build_labels();
end $$;

/* Label text: the Latin half of bilingual names, and the place rather than its council ("Majlis Bandaraya Ipoh" is Ipoh). */
create function map_label_name(name text) returns text language sql immutable as $$
  select regexp_replace(coalesce(nullif(trim(both ' /' from regexp_replace(name, '[\u0600-\u06ff\u0e00-\u0e7f]+', ' ', 'g')), ''), name), '^(Majlis )?(Bandaraya|Perbandaran) ', '') $$;

/* No population is published for most towns, so they are ranked by what is known: listings around the centre, population,
   being the seat a district is named after, and having a Chinese name. Estates and kampungs yield to the town they are in.
   The ranking is then thinned zoom by zoom so that each area shows its most important place first. */
create function map_build_labels() returns void language plpgsql as $$
declare z int; gap float8;
begin
  truncate map_labels;
  insert into map_labels
    select 'country', case country when 'TH' then 'Thailand' when 'BN' then 'Brunei' else map_label_name(coalesce(name_en, name)) end, 4, 1e9, st_transform(st_pointonsurface(geom), 3857)
    from geo_divisions c where subtype = 'country' and geom is not null and not exists (select 1 from geo_divisions r where r.country = c.country and r.subtype = 'region');
  insert into map_labels
    select case subtype when 'region' then 'state' else 'district' end, map_label_name(name), case subtype when 'region' then 5 else 9 end, st_area(p.geom) / 1e6, st_pointonsurface(p.geom)
    from geo_divisions g, lateral (select st_transform(d.geom, 3857) as geom from st_dump(g.geom) d order by st_area(d.geom) desc limit 1) p
    where subtype in ('region', 'county') and g.geom is not null;
  create temp table town on commit drop as
    select distinct on (name, state, st_snaptogrid(geom, 12000)) name, subtype, geom, null::int as minz,
      (n + coalesce(population, 0) / 250.0) * case when seat then 2.5 else 1 end * case when name_zh is not null then 1.6 else 1 end
        * case when name ~ '^(Kampung|Kg|Taman|SS|PJU|PJS|USJ|Seksyen|Bandar Baru|FELDA|Felda|RPT|Rancangan|Batu|Mukim|Desa|Pekan|Jeti|Ladang) ?' and not seat then 0.12 else 1 end as rank
    from (
      select map_label_name(g.name) as name, g.name_zh, g.state, g.subtype, g.population, p.geom,
        exists (select 1 from geo_divisions d where d.subtype in ('county', 'region') and d.state = g.state and map_label_name(d.name) = map_label_name(g.name)) as seat,
        coalesce((select sum(c.n) from map_cells c where c.tier = 11 and c.category = '*' and st_dwithin(c.geom, p.geom, 1500)), 0) as n
      from geo_divisions g, lateral (select st_transform(center, 3857) as geom) p
      where g.subtype in ('locality', 'macrohood', 'neighborhood') and g.name !~ ';' and exists (select 1 from geo_divisions r where r.country = g.country and r.subtype = 'region')
    ) q order by name, state, st_snaptogrid(geom, 12000), subtype = 'locality' desc, rank desc;
  create index on town using gist (geom);
  analyze town;
  for z in 5..12 loop
    gap := 40075016.68557849 / (1 << z) / 512 * 88;
    for pass in 1..3 loop -- one winner per grid cell each time, so later passes fill the gaps the first one leaves
      update town set minz = z where ctid in (
        select distinct on (floor(st_x(t.geom) / gap), floor(st_y(t.geom) / gap)) t.ctid from town t
        where t.minz is null and (t.subtype = 'locality' or (t.subtype = 'macrohood' and z >= 11))
          and t.rank > case z when 5 then 1500 when 6 then 500 when 7 then 150 when 8 then 40 when 9 then 10 else 0 end
          and not exists (select 1 from town o where o.minz is not null and st_dwithin(o.geom, t.geom, gap))
        order by floor(st_x(t.geom) / gap), floor(st_y(t.geom) / gap), t.rank desc);
    end loop;
  end loop;
  insert into map_labels select case when subtype = 'locality' then 'town' else 'area' end, name, coalesce(minz, 13), rank, geom from town;
  drop table town;
end $$;

-- An installation that already has its data gets the map without a new sync.
do $$ begin
  if exists (select 1 from open_places) then perform map_build_places(); end if;
  if exists (select 1 from geo_divisions) then perform map_build_divisions(); end if;
  if exists (select 1 from geo_roads) then perform map_build_roads(); end if;
end $$;
analyze map_land; analyze map_lines; analyze map_roads; analyze map_labels;

grant select on map_land, map_lines, map_roads, map_cells, map_labels to scout_app;

-- Every query here is short. Just-in-time compilation costs 200 ms and more per tile and saves nothing.
do $$ begin
  execute format('alter database %I set jit = off', current_database());
exception when insufficient_privilege then raise notice 'Ask the database owner to run: alter database % set jit = off', current_database();
end $$;
