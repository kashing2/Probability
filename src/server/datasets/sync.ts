import { cleanEmail, cleanUrl, isHostedProfile, normalizeName, parsePhone, socialNetwork } from '@/lib/normalize';
import { NON_PROSPECT_TOPS } from '@/lib/taxonomy';
import { json, system } from '../db';
import { COUNTRIES } from './countries';
import { bboxHits, latestRelease, scan, type Bbox, type ParquetRow as Row } from './overture';

type Progress = (message: string, done?: number, total?: number) => void | Promise<void>;
const MIN_CONFIDENCE = 0.4;

const names = (r: Row): Record<string, string> => {
  const c = r.names?.common;
  if (!c) return {};
  if (c instanceof Map) return Object.fromEntries(c);
  return Array.isArray(c) ? Object.fromEntries(c.map((x: Row) => [x.key, x.value])) : c;
};

/** Names people type for a place, beyond the official one. Keys are the official names. */
const EXTRA_ALIASES: Record<string, string[]> = {
  'Kuala Lumpur': ['kl', 'k l', '吉隆坡', 'wilayah persekutuan kuala lumpur'], 'Petaling Jaya': ['pj', '八打灵', '八打灵再也'], 'Johor Bahru': ['jb', 'johor bharu', '新山'],
  'Pulau Pinang': ['penang', '槟城', '檳城', '槟州'], 'George Town': ['georgetown', '乔治市'], Melaka: ['malacca', '马六甲', '馬六甲'], 'Kota Kinabalu': ['kk', '亚庇'], Ipoh: ['怡保'], 'Shah Alam': ['莎阿南'],
  'Subang Jaya': ['subang', '梳邦再也', '梳邦'], Klang: ['巴生'], Selangor: ['雪兰莪', '雪州'], Johor: ['johore', '柔佛'], Perak: ['霹雳'], Kedah: ['吉打'], Kelantan: ['吉兰丹'], Pahang: ['彭亨'], Terengganu: ['登嘉楼'],
  Perlis: ['玻璃市'], 'Negeri Sembilan': ['n9', 'negeri 9', '森美兰'], Sabah: ['沙巴'], Sarawak: ['砂拉越', '砂劳越'], Kuching: ['古晋'], Seremban: ['芙蓉'], Kuantan: ['关丹'], 'Alor Setar': ['alor star', '亚罗士打'],
  'Kota Bharu': ['哥打巴鲁'], Taiping: ['太平'], Miri: ['美里'], Sibu: ['诗巫'], Putrajaya: ['布城'], Labuan: ['纳闽'], Puchong: ['蒲种'], Kajang: ['加影'], Cheras: ['蕉赖'], Muar: ['麻坡'], 'Batu Pahat': ['峇株巴辖'], Kampar: ['金宝'],
  'Bukit Mertajam': ['bm', '大山脚'], Butterworth: ['北海'], 'Sungai Petani': ['双溪大年'], Sandakan: ['山打根'], Tawau: ['斗湖'], Langkawi: ['兰卡威'], 'Teluk Intan': ['安顺'], Sitiawan: ['实兆远'], Kluang: ['居銮'], Rawang: ['万挠'], Kepong: ['甲洞'], Ampang: ['安邦']
};
const alias = (s: string) => s.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

async function insertChunks(rows: Row[], size: number, fn: (chunk: Row[]) => Promise<unknown>) {
  for (let k = 0; k < rows.length; k += size) await fn(rows.slice(k, k + size));
}

/** States, districts and towns with polygons where they exist, plus neighbouring land for the basemap. */
export async function syncDivisions(country: string, release: string, log: Progress) {
  const c = COUNTRIES[country]!;
  const points: Row[] = [];
  await scan({
    release, theme: 'divisions', type: 'division', bbox: c.bbox, columns: ['id', 'geometry', 'country', 'subtype', 'names', 'region', 'population', 'bbox'],
    onRows: (rows) => void points.push(...rows.filter((r) => r.country === country && r.names?.primary))
  });
  await log(`divisions: ${points.length} names`);
  const areas: Row[] = [];
  await scan({
    release, theme: 'divisions', type: 'division_area', bbox: c.bbox, columns: ['id', 'geometry', 'country', 'subtype', 'names', 'region', 'division_id', 'class', 'is_land', 'bbox'],
    concurrency: 4,
    onRows: (rows) =>
      void areas.push(...rows.filter((r) => r.is_land && bboxHits(r.bbox, c.bbox) && (r.country === country || (c.neighbours.includes(r.country) && r.subtype === 'country'))))
  });
  await log(`divisions: ${areas.length} boundaries`);

  await system.begin(async (sql) => {
    await sql`delete from geo_divisions where country = ${country} or (subtype = 'country' and country = any(${c.neighbours}))`;
    await insertChunks(points, 500, (chunk) =>
      sql`insert into geo_divisions (id, country, subtype, name, name_en, name_ms, name_zh, aliases, state, population, center)
        select x.id, x.country, x.subtype, x.name, x.en, x.ms, x.zh, x.aliases, x.state, x.population, st_setsrid(st_geomfromgeojson(x.geom), 4326)
        from jsonb_to_recordset(${sql.json(json(chunk.map((r) => {
          const n = names(r), name = r.names.primary as string;
          const zh = n['zh-Hans'] ?? n.zh ?? null;
          return {
            id: r.id, country: r.country, subtype: r.subtype, name, en: n.en ?? null, ms: n.ms ?? null, zh, state: r.region ?? null,
            population: r.population == null ? null : Number(r.population), geom: r.geometry,
            aliases: [...new Set([name, n.en, n.ms, zh, n['zh-Hant'], ...(EXTRA_ALIASES[name] ?? [])].filter((s): s is string => !!s).map(alias).filter(Boolean))]
          };
        })))}) as x(id text, country text, subtype text, name text, en text, ms text, zh text, aliases text[], state text, population bigint, geom jsonb)
        on conflict (id) do nothing`
    );
    for (const a of areas) {
      const own = a.country === country;
      const g = sql.json(json(a.geometry));
      const poly = sql`st_multi(st_collectionextract(st_makevalid(st_setsrid(st_geomfromgeojson(${g}::jsonb), 4326)), 3))`;
      if (own) await sql`update geo_divisions set geom = ${poly} where id = ${a.division_id}`;
      else
        await sql`insert into geo_divisions (id, country, subtype, name, center, geom)
          select ${a.division_id}, ${a.country}, 'country', ${a.names.primary}, st_pointonsurface(g), g
          from (select st_multi(st_collectionextract(st_clipbybox2d(${poly}, st_expand(st_makeenvelope(${c.bbox[0]}, ${c.bbox[1]}, ${c.bbox[2]}, ${c.bbox[3]}, 4326), 2)), 3)) g) q
          where not st_isempty(g) on conflict (id) do nothing`;
    }
  });
  await system`analyze geo_divisions`;
  return points.length;
}

const ROAD_CLASSES = ['motorway', 'trunk', 'primary', 'secondary'];
export async function syncRoads(country: string, release: string, log: Progress) {
  const c = COUNTRIES[country]!;
  const rows: Row[] = [];
  await scan({
    release, theme: 'transportation', type: 'segment', bbox: c.bbox, columns: ['id', 'subtype', 'class', 'names', 'routes', 'geometry', 'bbox'], concurrency: 4,
    onProgress: (d, t) => void (d % 25 === 0 && log('roads', d, t)),
    onRows: (r) => {
      for (const x of r)
        if (x.subtype === 'road' && ROAD_CLASSES.includes(x.class as string) && bboxHits(x.bbox, c.bbox))
          rows.push({ id: x.id, class: x.class, name: x.names?.primary ?? null, ref: (x.routes as Row[] | null)?.find((q) => q.ref)?.ref ?? null, geom: x.geometry });
    }
  });
  await system.begin(async (sql) => {
    await sql`truncate geo_roads`;
    await insertChunks(rows, 1000, (chunk) =>
      sql`insert into geo_roads (id, class, name, ref, geom)
        select x.id, x.class, x.name, x.ref, st_simplifypreservetopology(st_setsrid(st_geomfromgeojson(x.geom), 4326), 0.00005)
        from jsonb_to_recordset(${sql.json(json(chunk))}) as x(id text, class text, name text, ref text, geom jsonb) on conflict (id) do nothing`
    );
  });
  await system`analyze geo_roads`;
  await log(`roads: ${rows.length}`);
  return rows.length;
}

const pg = (v: unknown): string =>
  v === null || v === undefined ? '\\N' : String(v).replace(/\\/g, '\\\\').replace(/\t/g, ' ').replace(/\r?\n/g, ' ').replace(/\u0000/g, '');
const pgArray = (a: string[]) => pg(`{${a.map((s) => `"${s.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`).join(',')}}`);

/** Turns one Overture place into a listing row, or null when it is not a usable business record. */
export function toListing(r: Row, country: string) {
  const name = (r.names?.primary as string | undefined)?.replace(/\s+/g, ' ').trim();
  const a = r.addresses?.[0];
  if (!name || a?.country !== country || r.confidence < MIN_CONFIDENCE || r.operating_status === 'permanently_closed') return null;
  const top = (r.taxonomy?.hierarchy?.[0] as string | undefined) ?? null;
  if (top && NON_PROSPECT_TOPS.includes(top)) return null;
  const urls = ((r.websites as string[] | null) ?? []).map(cleanUrl).filter((u): u is string => !!u);
  const socials = new Set(((r.socials as string[] | null) ?? []).map(cleanUrl).filter((u): u is string => !!u));
  // A "website" that is really a Facebook page or marketplace shop is a profile, not a website.
  const websites = urls.filter((u) => !isHostedProfile(u));
  for (const u of urls) if (isHostedProfile(u) && socialNetwork(u)) socials.add(u);
  const sources = ((r.sources as Row[] | null) ?? []).filter((s) => s.dataset !== 'Overture');
  return {
    id: r.id as string, name: name.slice(0, 300), name_norm: normalizeName(name).slice(0, 300),
    category: (r.taxonomy?.primary as string | undefined) ?? null, top,
    websites, emails: [...new Set(((r.emails as string[] | null) ?? []).map(cleanEmail).filter((e): e is string => !!e))],
    phones: [...new Set(((r.phones as string[] | null) ?? []).map((p) => parsePhone(p, country)?.e164).filter((p): p is string => !!p))],
    socials: [...socials], brand: (r.brand?.names?.primary as string | undefined) ?? null,
    address: a.freeform || null, locality: a.locality || null, postcode: a.postcode || null,
    confidence: r.confidence as number, status: (r.operating_status as string | null) ?? null,
    presence: websites.length ? 'website' : socials.size ? 'social_only' : 'none',
    sources: sources.map((s) => ({ dataset: s.dataset, license: s.license, record_id: s.record_id, updated: s.update_time })),
    updated: sources.map((s) => s.update_time as string | null).filter(Boolean).sort().at(-1) ?? null,
    lon: (r.bbox.xmin + r.bbox.xmax) / 2, lat: (r.bbox.ymin + r.bbox.ymax) / 2
  };
}

export async function syncPlaces(country: string, release: string, log: Progress, bbox?: Bbox) {
  const c = COUNTRIES[country]!;
  const area = bbox ?? c.bbox;
  // A dedicated connection keeps the staging table alive while COPY streams rows into it.
  const conn = await system.reserve();
  let rows = 0;
  try {
    await conn`create temp table stage (id text, name text, name_norm text, category text, top_category text, websites text[], emails text[], phones text[], socials text[], brand text,
      address text, locality text, postcode text, confidence real, operating_status text, presence text, sources jsonb, source_updated_at timestamptz, lon float8, lat float8)`;
    const copy = await conn`copy stage from stdin`.writable();
    const write = (text: string) => new Promise<void>((ok, fail) => copy.write(text, (e?: Error | null) => (e ? fail(e) : ok())));
    await scan({
      release, theme: 'places', type: 'place', bbox: area,
      columns: ['id', 'confidence', 'websites', 'emails', 'socials', 'phones', 'brand', 'addresses', 'names', 'sources', 'operating_status', 'taxonomy', 'bbox'],
      onProgress: (d, t) => void (d % 10 === 0 && log(`places: ${rows}`, d, t)),
      onRows: async (batch) => {
        let text = '';
        for (const r of batch) {
          if (!bboxHits(r.bbox, area)) continue;
          const p = toListing(r, country);
          if (!p) continue;
          rows++;
          text += [
            pg(p.id), pg(p.name), pg(p.name_norm), pg(p.category), pg(p.top), pgArray(p.websites), pgArray(p.emails), pgArray(p.phones), pgArray(p.socials), pg(p.brand),
            pg(p.address), pg(p.locality), pg(p.postcode), pg(p.confidence), pg(p.status), pg(p.presence), pg(JSON.stringify(p.sources)), pg(p.updated), p.lon, p.lat
          ].join('\t') + '\n';
        }
        if (text) await write(text);
      }
    });
    await new Promise<void>((ok, fail) => {
      copy.once('error', fail);
      copy.once('finish', () => ok());
      copy.end();
    });
    if (rows < 1) throw new Error('The dataset returned no places for this area.');
    await log(`places: ${rows} downloaded, matching to states and districts`);
    await conn`begin`;
    await conn`create temp table area on commit drop as
      select subtype, coalesce(state, '') as state, name, st_subdivide(geom, 128) as geom from geo_divisions where country = ${country} and subtype in ('region', 'county') and geom is not null`;
    await conn`create index on area using gist (geom)`;
    await conn`analyze area`;
    await conn`delete from open_places where country = ${country} ${bbox ? conn`and geom && st_makeenvelope(${area[0]}, ${area[1]}, ${area[2]}, ${area[3]}, 4326)` : conn``}`;
    await conn`insert into open_places (id, country, name, name_norm, category, top_category, websites, emails, phones, socials, brand, address, locality, postcode, state, district,
        confidence, operating_status, presence, sources, source_updated_at, release, geom)
      select s.id, ${country}, s.name, s.name_norm, s.category, s.top_category, s.websites, s.emails, s.phones, s.socials, s.brand, s.address, s.locality, s.postcode, r.state, d.name,
        s.confidence, s.operating_status, s.presence, s.sources, s.source_updated_at, ${release}, g.geom
      from (select distinct on (id) * from stage) s
      cross join lateral (select st_setsrid(st_makepoint(s.lon, s.lat), 4326) as geom) g
      left join lateral (select state from area where subtype = 'region' and st_intersects(area.geom, g.geom) limit 1) r on true
      left join lateral (select name from area where subtype = 'county' and st_intersects(area.geom, g.geom) limit 1) d on true
      on conflict (id) do nothing`;
    await conn`commit`;
  } catch (e) {
    await conn`rollback`.catch(() => {});
    throw e;
  } finally {
    await conn`drop table if exists stage`.catch(() => {});
    conn.release();
  }
  await system`analyze open_places`;
  await log('places: building map density');
  await system.begin(async (sql) => {
    await sql`truncate open_place_cells`;
    for (const [zoom, size] of [[4, 0.35], [6, 0.12], [8, 0.035], [10, 0.01]] as const)
      await sql`insert into open_place_cells (zoom, top_category, presence, n, geom)
        select ${zoom}, coalesce(top_category, 'other'), presence, count(*), st_setsrid(st_makepoint(avg(st_x(geom)), avg(st_y(geom))), 4326)
        from open_places group by st_snaptogrid(geom, ${size}), 2, 3`;
  });
  await system`analyze open_place_cells`;
  return rows;
}

export async function syncDataset(o: { country: string; parts?: ('divisions' | 'roads' | 'places')[]; bbox?: Bbox; release?: string; log?: Progress }) {
  if (!COUNTRIES[o.country]) throw new Error(`Country ${o.country} is not configured.`);
  const log: Progress = o.log ?? (() => {});
  const release = o.release ?? (await latestRelease());
  const [run] = await system`insert into dataset_syncs (dataset, country, release) values ('overture', ${o.country}, ${release}) returning id`;
  try {
    const parts = o.parts ?? ['divisions', 'roads', 'places'];
    if (parts.includes('divisions')) await syncDivisions(o.country, release, log);
    if (parts.includes('places')) await syncPlaces(o.country, release, log, o.bbox);
    if (parts.includes('roads')) await syncRoads(o.country, release, log);
    // The Business Map draws simplified copies of these tables (db/migrations/0004_map.sql).
    await log('map: preparing layers');
    for (const p of parts) await system`select ${system.unsafe(`map_build_${p}`)}()`;
    const [n] = await system`select count(*)::int as n from open_places where country = ${o.country}`;
    await system`update dataset_syncs set status = 'succeeded', rows = ${n!.n}, finished_at = now() where id = ${run!.id}`;
    return { release, rows: n!.n as number };
  } catch (e) {
    await system`update dataset_syncs set status = 'failed', error = ${String(e).slice(0, 500)}, finished_at = now() where id = ${run!.id}`;
    throw e;
  }
}
