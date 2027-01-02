import type { z } from 'zod';
import { markerClass, placeKey, type AreaShape, type AreaSummary, type Bbox, type LeadPoint, type OpenListing, type PlaceHit, type Presence } from '@/lib/geo';
import { industryById } from '@/lib/taxonomy';
import { businessWhere } from './businesses';
import { system, type Scope, type Tx } from './db';
import { assertContactable } from './crm/activities';
import { createFollowUp } from './crm/follow-ups';
import { AppError, badRequest, notFound } from './errors';
import type { visitsBody } from './map-schemas';
import type { businessQuery } from './schemas';

/** Open listings, boundaries and roads are shared reference data, so tiles are read outside the tenant role. Leads never are. */

/* ---------- vector tiles ---------- */

export interface TileId { z: number; x: number; y: number }
/** Accepts only plain decimal coordinates that exist at that zoom. */
export function tileId(p: Record<string, string>, maxZoom: number): TileId {
  const [z, x, y] = [p.z, p.x, p.y].map((v) => (/^\d{1,6}$/.test(v ?? '') ? Number(v) : NaN)) as [number, number, number];
  if (!(z >= 0 && z <= maxZoom && x < 2 ** z && y < 2 ** z)) throw badRequest('This map tile does not exist.');
  return { z, x, y };
}
/** Tiles are addressed by dataset version (`?v=`), so the browser may keep them for a long time.
 * Next removes a content-encoding set here, so compression is left to the reverse proxy and tiles are kept small instead. */
export const tileResponse = (mvt: Uint8Array) =>
  new Response(mvt.length ? new Uint8Array(mvt) : null, {
    status: mvt.length ? 200 : 204, headers: { 'content-type': 'application/vnd.mapbox-vector-tile', 'cache-control': 'private, max-age=604800', vary: 'Cookie' }
  });

const tierFor = (z: number) => (z <= 5 ? 5 : z <= 7 ? 7 : z <= 9 ? 9 : z <= 11 ? 11 : 14);
const roadClasses = (z: number) => (z < 6 ? [] : z < 7 ? ['motorway'] : z < 9 ? ['motorway', 'trunk'] : z < 11 ? ['motorway', 'trunk', 'primary'] : ['motorway', 'trunk', 'primary', 'secondary']);

/** Land, boundaries, roads and place names. The layers are prepared by db/migrations/0004_map.sql. */
export async function baseTile({ z, x, y }: TileId): Promise<Uint8Array> {
  const tier = tierFor(z);
  const [r] = await system`
    with t as (select st_tileenvelope(${z}, ${x}, ${y}) as env, st_tileenvelope(${z}, ${x}, ${y}, margin => 0.0157) as buf)
    select
      (select coalesce(st_asmvt(q, 'land', 4096, 'g'), '') from (select own, st_asmvtgeom(geom, env, 4096, 64) as g from map_land, t where tier = ${tier} and geom && buf) q) ||
      (select coalesce(st_asmvt(q, 'lines', 4096, 'g'), '') from (select kind, st_asmvtgeom(geom, env, 4096, 64) as g from map_lines, t where tier = ${tier} and geom && buf and (kind <> 'district' or ${z >= 8})) q) ||
      (select coalesce(st_asmvt(q, 'roads', 4096, 'g'), '') from (
        select class, name, ref, st_asmvtgeom(geom, env, 4096, 64) as g from map_roads, t where tier = ${tier} and geom && buf and class = any(${roadClasses(z)})) q) ||
      (select coalesce(st_asmvt(q, 'labels', 4096, 'g'), '') from (
        select kind, name, minz, rank, st_asmvtgeom(geom, env, 4096, 256) as g from map_labels, t
        where geom && st_tileenvelope(${z}, ${x}, ${y}, margin => 0.0625) and minz <= ${z} + 1 order by rank desc limit ${z >= 13 ? 160 : 90}) q) as mvt`;
  return r!.mvt as Uint8Array;
}

export interface ListingFilter { industry?: string[]; presence?: Presence[] }
/** Dataset categories for the chosen industries, or null for everything. */
const categoriesOf = (industry?: string[]) => (industry?.length ? industry.flatMap((i) => industryById.get(i)?.categories ?? []) : null);

export const PLACES_MAX_ZOOM = 15;
/** One tile never carries more points than this. The rest appear when the person zooms in; layer "meta" says how many there are. */
const POINT_CAP: Record<number, number> = { 13: 2500, 14: 4000, 15: 6000 };

/** Open listings: counts per grid cell up to zoom 12, then the businesses themselves. Names come with the last zoom, the first at which there is room to write them. */
export async function placesTile({ z, x, y }: TileId, f: ListingFilter): Promise<Uint8Array> {
  const cats = categoriesOf(f.industry);
  const presence = f.presence?.length ? f.presence : null;
  if (z <= 11) {
    const [r] = await system`
      with t as (select st_tileenvelope(${z}, ${x}, ${y}) as env)
      select coalesce(st_asmvt(q, 'cells', 4096, 'g'), '') as mvt from (
        select n, st_asmvtgeom(p, env, 4096, 128) as g from (
          select sum(n)::int as n, (array_agg(geom order by n desc))[1] as p
          from map_cells where tier = ${tierFor(z)} and geom && st_tileenvelope(${z}, ${x}, ${y}, margin => 0.03) and category = any(${cats ?? ['*']}) ${presence ? system`and presence = any(${presence})` : system``}
          group by cx, cy) c, t) q`;
    return r!.mvt as Uint8Array;
  }
  const where = system`p.geom && st_transform(st_tileenvelope(${z}, ${x}, ${y}, margin => ${z === 12 ? 0.02 : 0}), 4326) ${cats ? system`and p.category = any(${cats})` : system``} ${presence ? system`and p.presence = any(${presence})` : system``}`;
  if (z === 12) {
    const [r] = await system`
      with t as (select st_tileenvelope(${z}, ${x}, ${y}) as env, (40075016.68557849 / 4096 / 96)::float8 as size)
      select coalesce(st_asmvt(q, 'cells', 4096, 'g'), '') as mvt from (
        select n, st_asmvtgeom(p, env, 4096, 128) as g from (
          select count(*)::int as n, (array_agg(g))[1] as p from (select st_transform(geom, 3857) as g from open_places p where ${where} offset 0) a, t
          group by floor(st_x(g) / size), floor(st_y(g) / size)) c, t) q`;
    return r!.mvt as Uint8Array;
  }
  const cap = POINT_CAP[z]!;
  // Listing ids are random, so the first N by id are an even sample of a crowded tile rather than one corner of it.
  const [r] = await system`
    with t as (select st_tileenvelope(${z}, ${x}, ${y}) as env),
    hit as materialized (select id, name, category, presence, geom from open_places p where ${where}),
    pick as (select * from hit order by id limit ${cap})
    select
      (select coalesce(st_asmvt(q, 'listings', 4096, 'g'), '') from (select id, ${z === PLACES_MAX_ZOOM ? system`left(name, 80) as name,` : system``} category, presence, st_asmvtgeom(st_transform(geom, 3857), env, 4096, 0) as g from pick, t) q) ||
      (select coalesce(st_asmvt(q, 'meta', 4096, 'g'), '') from (select n as total, least(n, ${cap}) as shown, st_asmvtgeom(st_centroid(env), env, 4096, 0) as g from (select count(*)::int as n from hit) c, t where n > 0) q) as mvt`;
  return r!.mvt as Uint8Array;
}

/** What the page needs to know before drawing: whether reference data is loaded, and its version for cache addressing. */
export async function mapData(): Promise<{ version: number; listings: boolean; boundaries: boolean }> {
  const [r] = await system`select coalesce((select max(id) from dataset_syncs where status = 'succeeded'), 0)::int as version,
    exists (select 1 from map_cells) as listings, exists (select 1 from map_land) as boundaries`;
  return r as never;
}

/* ---------- the organisation's leads ---------- */

type Filters = z.output<typeof businessQuery>;
export const LEAD_CAP = 20_000;
const leadColumns = (sql: Tx) => sql`b.id, b.name, b.opportunity_score as score, b.website_status, b.digital_maturity, b.stage, b.is_sample as sample, b.do_not_contact as dnc, st_x(b.geom) as lng, st_y(b.geom) as lat`;
const toPoint = (r: Record<string, unknown>): LeadPoint => {
  const { digital_maturity, ...p } = r as unknown as LeadPoint & { digital_maturity: number | null };
  return { ...p, cls: markerClass({ score: p.score, website_status: p.website_status, digital_maturity }) };
};

/** Best leads first, so when there are more than the map can carry the ones left out matter least. The total is always reported. */
export async function mapLeads(sql: Tx, scope: Scope, f: Filters) {
  const where = businessWhere(sql, f, scope);
  const rows = await sql`select ${leadColumns(sql)} from businesses b where ${where} and b.geom is not null order by b.opportunity_score desc nulls last, b.id limit ${LEAD_CAP}`;
  const [c] = await sql`select count(b.geom)::int as located, count(*)::int as total from businesses b where ${where}`;
  return {
    type: 'FeatureCollection' as const,
    total: c!.located as number,
    /** Leads that match but have no coordinates, so they cannot be drawn. */
    unlocated: (c!.total - c!.located) as number,
    capped: c!.located > LEAD_CAP,
    features: rows.map((r) => {
      const { lng, lat, ...properties } = toPoint(r);
      return { type: 'Feature' as const, geometry: { type: 'Point' as const, coordinates: [+lng.toFixed(6), +lat.toFixed(6)] }, properties };
    })
  };
}

/* ---------- places ---------- */

const placeColumns = () => system`g.id, g.name, g.name_en, g.name_ms, g.name_zh, g.subtype, g.state, st_x(g.center) as lng, st_y(g.center) as lat,
  case when g.geom is null then null else array[st_xmin(g.geom), st_ymin(g.geom), st_xmax(g.geom), st_ymax(g.geom)] end as bbox`;

/** Finds states, districts, towns and neighbourhoods by any stored name: English, Malay, Chinese or everyday ("KL", "PJ"). */
export async function searchPlaces(q: string, limit = 8): Promise<PlaceHit[]> {
  const key = placeKey(q);
  if (!key) return [];
  const like = key.replace(/[%_\\]/g, '\\$&');
  // Ranked on light columns first. Reading every matching boundary just to sort it takes over a second.
  const rows = await system`
    with hit as materialized (
      select g.id, g.subtype, g.population, g.name, st_transform(g.center, 3857) as p, m.quality from geo_divisions g
      cross join lateral (select min(case when a = ${key} then 0 when a like ${`${like}%`} then 1 when a like ${`% ${like}%`} then 2 else 3 end) as quality from unnest(g.aliases) a where a like ${`%${like}%`}) m
      where m.quality is not null and g.subtype in ('region', 'county', 'locality', 'macrohood', 'neighborhood')),
    best as materialized (
      select h.id, row_number() over (order by h.quality, case h.subtype when 'region' then 0 when 'locality' then 1 when 'county' then 2 when 'macrohood' then 3 else 4 end, h.population desc nulls last,
        (select max(rank) from map_labels l where l.geom && h.p and l.kind in ('town', 'area')) desc nulls last, length(h.name), h.id) as n from hit h order by n limit ${limit})
    select ${placeColumns()} from best join geo_divisions g using (id) order by best.n`;
  return rows as unknown as PlaceHit[];
}

/** States, and districts by state, for choosing an area without the pointer. */
export async function listRegions(): Promise<PlaceHit[]> {
  return (await system`select ${placeColumns()} from geo_divisions g where g.subtype in ('region', 'county') and g.geom is not null order by g.subtype desc, g.name`) as unknown as PlaceHit[];
}

/** One place with an outline light enough to draw: detail is kept in proportion to its size. */
export async function placeOutline(id: string): Promise<PlaceHit & { outline: object | null }> {
  const [r] = await system`select ${placeColumns()},
      st_asgeojson(st_simplifypreservetopology(g.geom, greatest(st_xmax(g.geom) - st_xmin(g.geom), st_ymax(g.geom) - st_ymin(g.geom)) / 2500), 5)::jsonb as outline
    from geo_divisions g where g.id = ${id} and g.subtype <> 'country'`;
  if (!r) throw notFound('Place');
  return r as never;
}

/* ---------- open listings ---------- */

/** The source's facts about one business, and the lead it was already saved as, if any. */
export async function openListing(sql: Tx, id: string) {
  const [r] = await sql`select p.id, p.name, p.category, p.presence, p.websites, p.socials, p.phones, p.emails, p.address, p.locality, p.postcode, p.state, p.confidence::float8 as confidence, p.source_updated_at, p.release,
      st_x(p.geom) as lng, st_y(p.geom) as lat, (select b.business_id from business_sources b where b.provider = 'overture' and b.external_id = p.id) as lead_id
    from open_places p where p.id = ${id}`;
  if (!r) throw notFound('Listing');
  return r;
}

/** Counts and the first records inside an area, for the organisation's leads and for open listings. */
export async function areaSummary(sql: Tx, scope: Scope, shape: Pick<AreaShape & { type: 'place' }, 'id'> | { bbox: Bbox }, f: Filters, lf: ListingFilter): Promise<AreaSummary> {
  const [place] = 'id' in shape ? await sql`select id, subtype, state, geom is null as pointless from geo_divisions where id = ${shape.id} and subtype <> 'country'` : [];
  if ('id' in shape && (!place || place.pointless)) throw notFound('Boundary');
  const inside = (col: ReturnType<Tx>) => ('bbox' in shape
    ? sql`${col} && st_makeenvelope(${shape.bbox[0]}, ${shape.bbox[1]}, ${shape.bbox[2]}, ${shape.bbox[3]}, 4326)`
    : sql`st_intersects(${col}, (select geom from geo_divisions where id = ${shape.id}))`);
  const lw = sql`${businessWhere(sql, f, scope)} and ${inside(sql`b.geom`)}`;
  const leads = (await sql`select ${leadColumns(sql)} from businesses b where ${lw} order by b.opportunity_score desc nulls last, b.name`).map(toPoint);
  const classes = { high: 0, moderate: 0, strong: 0, unclear: 0 };
  for (const l of leads) classes[l.cls]++;

  const cats = categoriesOf(lf.industry);
  // Whole states use the state recorded at load time: testing 150,000 points against a boundary would take seconds.
  const pw = sql`${place?.subtype === 'region' ? sql`p.state = ${place.state}` : inside(sql`p.geom`)} ${cats ? sql`and p.category = any(${cats})` : sql``} ${lf.presence?.length ? sql`and p.presence = any(${lf.presence})` : sql``}`;
  const by = await sql`select p.presence, count(*)::int as n from open_places p where ${pw} group by 1`;
  // Records without a website listed first, then those the source is surest about.
  const items = await sql`select q.*, (select b.business_id from business_sources b where b.provider = 'overture' and b.external_id = q.id) as lead_id
    from (select p.id, p.name, p.category, p.presence, st_x(p.geom) as lng, st_y(p.geom) as lat from open_places p where ${pw} order by (p.presence = 'website'), p.confidence desc, p.id limit 60) q`;
  const [s] = await sql`select count(*)::int as n from business_sources x join open_places p on p.id = x.external_id where x.provider = 'overture' and ${pw}`;
  const presence = { website: 0, social_only: 0, none: 0 } as Record<Presence, number>;
  for (const r of by) presence[r.presence as Presence] = r.n;
  return {
    leads: { total: leads.length, items: leads.slice(0, 300), classes },
    listings: { total: by.reduce((n, r) => n + r.n, 0), presence, saved: s!.n, items: items as unknown as OpenListing[] }
  };
}

/* ---------- visits ---------- */

export interface VisitResult { id: string; name: string; due_at: string; status: 'scheduled' | 'already' | 'blocked'; reason?: string }
/**
 * Creates one follow-up of kind "visit" per stop, in order, spaced by `every` minutes. Leads marked do not contact are
 * refused one by one, and a lead that already has an open visit that day is left alone, so sending twice is harmless.
 */
export async function scheduleVisits(sql: Tx, scope: Scope, b: z.output<typeof visitsBody>, title = (name: string) => `Visit ${name}`): Promise<{ items: VisitResult[]; scheduled: number }> {
  const [org] = await sql`select timezone, ${b.date}::date < (now() at time zone timezone)::date as past from organizations where id = ${scope.orgId}`;
  if (org!.past) throw badRequest('Choose today or a later date.');
  const ids = [...new Set(b.ids)];
  const [h = 0, m = 0] = b.start.split(':').map(Number);
  if (h * 60 + m + (ids.length - 1) * b.every >= 24 * 60) throw badRequest('These visits run past midnight. Remove some stops or shorten the time per stop.');
  const leads = new Map((await sql`select id, name from businesses where id = any(${ids}) and merged_into is null`).map((r) => [r.id as string, r.name as string]));
  if (leads.size !== ids.length) throw new AppError(404, 'One of these leads no longer exists. Reload the map and try again.');
  const items: VisitResult[] = [];
  let slot = 0;
  for (const id of ids) {
    const name = leads.get(id)!;
    const [t] = await sql`select ((${b.date}::date + ${b.start}::time) + make_interval(mins => ${slot * b.every})) at time zone ${org!.timezone} as due`;
    const due_at = (t!.due as Date).toISOString();
    try {
      await assertContactable(sql, id);
    } catch (e) {
      if (!(e instanceof AppError)) throw e;
      items.push({ id, name, due_at, status: 'blocked', reason: 'Marked do not contact' });
      continue;
    }
    const [open] = await sql`select due_at from follow_ups where business_id = ${id} and kind = 'visit' and done_at is null and (due_at at time zone ${org!.timezone})::date = ${b.date}::date limit 1`;
    if (open) {
      items.push({ id, name, due_at: (open.due_at as Date).toISOString(), status: 'already' });
      slot++;
      continue;
    }
    await createFollowUp(sql, scope, { business_id: id, kind: 'visit', title: title(name).slice(0, 200), due_at, assigned_to: scope.userId });
    items.push({ id, name, due_at, status: 'scheduled' });
    slot++;
  }
  return { items, scheduled: items.filter((i) => i.status === 'scheduled').length };
}
