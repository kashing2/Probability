import { VectorTile } from '@mapbox/vector-tile';
import { PbfReader } from 'pbf';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createBusiness, setStage, type BusinessInput } from '@/server/businesses';
import { closeDb, system, withOrg, type Scope } from '@/server/db';
import { areaSummary, baseTile, mapLeads, placeOutline, placesTile, scheduleVisits, searchPlaces, tileId } from '@/server/map';
import { areaQuery, visitsBody } from '@/server/map-schemas';
import { businessQuery } from '@/server/schemas';
import { addDays, klDay } from '@/lib/dates';
import { makeOrg } from './helpers';

const read = (b: Uint8Array) => new VectorTile(new PbfReader(b));
const tileAt = (lng: number, lat: number, z: number) => {
  const n = 2 ** z, r = (lat * Math.PI) / 180;
  return { z, x: Math.floor(((lng + 180) / 360) * n), y: Math.floor(((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * n) };
};
const props = (b: Uint8Array, layer: string) => { const l = read(b).layers[layer]; return l ? Array.from({ length: l.length }, (_, i) => l.feature(i).properties) : []; };
const IPOH = [101.09, 4.597] as const;
/** Listings go here, far from those other test files leave around Ipoh. */
const SABAH = [116.1, 5.95] as const;

beforeAll(async () => {
  const box = (w: number, s: number, e: number, n: number) => system`st_multi(st_makeenvelope(${w}, ${s}, ${e}, ${n}, 4326))`;
  const div = (id: string, subtype: string, name: string, aliases: string[], c: readonly [number, number], state: string | null, geom: ReturnType<typeof box> | null, zh: string | null = null) =>
    system`insert into geo_divisions (id, country, subtype, name, name_zh, aliases, state, population, center, geom) values (${id}, 'MY', ${subtype}, ${name}, ${zh}, ${aliases}, ${state}, 100000, st_setsrid(st_makepoint(${c[0]}, ${c[1]}), 4326), ${geom ?? system`null`})`;
  await div('my', 'country', 'Malaysia', ['malaysia', '马来西亚'], [102, 4], null, box(100, 1, 104, 7), '马来西亚');
  await div('perak', 'region', 'Perak', ['perak', '霹雳'], [101, 4.8], 'MY-08', box(100.5, 4, 101.5, 5.6), '霹雳');
  await div('penang', 'region', 'Pulau Pinang', ['pulau pinang', 'penang', '槟城'], [100.3, 5.4], 'MY-07', box(100.1, 4.8, 100.5, 5.6), '槟城');
  await div('kinta', 'county', 'Kinta', ['kinta'], [101.1, 4.5], 'MY-08', box(100.5, 4, 101.5, 4.8));
  await div('larut', 'county', 'Larut', ['larut'], [100.8, 5.2], 'MY-08', box(100.5, 4.8, 101.5, 5.6));
  await div('sabah', 'region', 'Sabah', ['sabah', '沙巴'], SABAH, 'MY-12', box(115.5, 5.5, 116.5, 6.5), '沙巴');
  await div('ipoh', 'locality', 'Ipoh', ['ipoh', '怡保'], IPOH, 'MY-08', null, '怡保');
  await system`insert into geo_roads (id, class, name, geom) values ('r1', 'motorway', 'Lebuhraya Utara-Selatan', st_setsrid(st_makeline(st_makepoint(101.05, 4.5), st_makepoint(101.12, 4.7)), 4326))`;
  const rows = [['p1', 'dental_clinic', 'none', 0], ['p2', 'dental_clinic', 'website', 0.0004], ['p3', 'restaurant', 'social_only', 0.0008], ['p4', 'restaurant', 'none', 0.0012]] as const;
  for (const [id, category, presence, d] of rows)
    await system`insert into open_places (id, country, name, name_norm, category, presence, confidence, release, state, geom) values (${id}, 'MY', ${`Kedai ${id}`}, ${`kedai ${id}`}, ${category}, ${presence}, 0.9, 'test', 'MY-12', st_setsrid(st_makepoint(${SABAH[0] + d}, ${SABAH[1]}), 4326))`;
  await system`select map_build_divisions(), map_build_roads()`;
  await system`select map_build_places()`;
  await system`select map_build_labels()`;
});
// Reference tables are shared by every test file, so the next one must find them as this one did.
afterAll(async () => {
  await system`delete from open_places where id = any(${['p1', 'p2', 'p3', 'p4']})`;
  await system`delete from geo_roads where id = 'r1'`;
  await system`delete from geo_divisions where id = any(${['my', 'perak', 'penang', 'kinta', 'larut', 'ipoh', 'sabah']})`;
  await closeDb();
});

describe('tiles', () => {
  it('draws land, boundaries, roads and labels as a readable vector tile', async () => {
    const t = tileAt(...IPOH, 8);
    const layers = read(await baseTile(t)).layers;
    expect(layers.land!.length).toBeGreaterThan(0);
    expect(new Set(props(await baseTile(t), 'lines').map((p) => p.kind))).toEqual(new Set(['coast', 'state', 'district']));
    expect(props(await baseTile(tileAt(101.085, 4.6, 12)), 'roads')[0]).toMatchObject({ class: 'motorway' });
    expect(props(await baseTile(t), 'labels').map((p) => p.name)).toContain('Ipoh');
  });
  it('shows counts from far away and single listings from near, with the same filters', async () => {
    const total = async (z: number, f = {}) => { const b = await placesTile(tileAt(...SABAH, z), f); return props(b, 'cells').reduce((n, p) => n + Number(p.n), 0) + props(b, 'listings').length; };
    for (const z of [6, 11, 12, 15]) {
      expect(await total(z), `zoom ${z}`).toBe(4);
      expect(await total(z, { presence: ['none'] }), `zoom ${z}`).toBe(2);
      expect(await total(z, { industry: ['dental'] }), `zoom ${z}`).toBe(2);
      expect(await total(z, { industry: ['dental'], presence: ['none'] }), `zoom ${z}`).toBe(1);
    }
    expect(props(await placesTile(tileAt(...SABAH, 15), {}), 'listings').find((p) => p.id === 'p1')).toMatchObject({ name: 'Kedai p1', presence: 'none' });
  });
  it('is empty over the sea and refuses addresses that do not exist', async () => {
    expect((await placesTile(tileAt(108, 4, 8), {})).length).toBe(0);
    for (const bad of [{ z: '3.5', x: '0', y: '0' }, { z: '2', x: '4', y: '0' }, { z: '-1', x: '0', y: '0' }, { z: '22', x: '0', y: '0' }, { z: '5', x: '1e1', y: '0' }]) expect(() => tileId(bad, 15), JSON.stringify(bad)).toThrow();
    expect(tileId({ z: '5', x: '10', y: '15' }, 15)).toEqual({ z: 5, x: 10, y: 15 });
  });
});

describe('place search', () => {
  it('finds a place by its English, Malay or Chinese name', async () => {
    const first = async (q: string) => (await searchPlaces(q))[0]?.id;
    expect(await Promise.all(['Ipoh', '怡保', 'penang', 'Pulau Pinang', '槟城', '霹雳', 'kint'].map(first))).toEqual(['ipoh', 'ipoh', 'penang', 'penang', 'penang', 'perak', 'kinta']);
    expect(await searchPlaces('%')).toEqual([]);
  });
  it('gives the outline of an area', async () => expect((await placeOutline('kinta')).outline).toHaveProperty('type', 'Polygon'));
});

const add = (o: Scope, input: BusinessInput) => withOrg(o, async (sql) => (await createBusiness(sql, o, input, { provider: 'manual' })).id);

describe('leads on the map', () => {
  it('belong to one organisation and follow the filters', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const one = await add(a, { name: 'Klinik Pergigian Satu', industry: 'dental', lat: 4.6, lng: 101.09 });
    await add(a, { name: 'Restoran Jauh', industry: 'restaurant', lat: 5.4, lng: 100.3 });
    await add(a, { name: 'Tanpa Lokasi' });
    await add(b, { name: 'Milik Orang Lain', industry: 'dental', lat: 4.6, lng: 101.09 });
    const get = (o: Scope, q = {}) => withOrg(o, (sql) => mapLeads(sql, o, businessQuery.parse(q)));
    const all = await get(a);
    expect(all).toMatchObject({ total: 2, unlocated: 1, capped: false });
    expect(all.features.map((f) => f.properties.name).sort()).toEqual(['Klinik Pergigian Satu', 'Restoran Jauh']);
    expect((await get(a, { industry: 'dental' })).features.map((f) => f.properties.id)).toEqual([one]);
    expect((await get(a, { bbox: '100,5,100.5,5.6' })).features.map((f) => f.properties.name)).toEqual(['Restoran Jauh']);
    expect((await get(b)).total).toBe(1);
  });
  it('counts an area with its own leads only, and marks listings that are already saved', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const id = await withOrg(a, async (sql) => (await createBusiness(sql, a, { name: 'Kedai p1', lat: SABAH[1], lng: SABAH[0] }, { provider: 'overture', external_id: 'p1' })).id);
    const get = (o: Scope, q: object) => { const f = areaQuery.parse(q); return withOrg(o, (sql) => areaSummary(sql, o, f.place ? { id: f.place } : { bbox: f.bbox as never }, f, { industry: f.listing_industry, presence: f.presence })); };
    const mine = await get(a, { place: 'sabah' });
    expect(mine.leads.total).toBe(1);
    expect(mine.listings).toMatchObject({ total: 4, saved: 1, presence: { none: 2, social_only: 1, website: 1 } });
    expect(mine.listings.items.find((l) => l.id === 'p1')!.lead_id).toBe(id);
    const theirs = await get(b, { bbox: '116,5.9,116.2,6' });
    expect(theirs.leads.total).toBe(0);
    expect(theirs.listings.items.every((l) => !l.lead_id)).toBe(true);
    expect((await get(a, { place: 'penang' })).listings.total).toBe(0);
  });
});

describe('visits', () => {
  it('become follow-ups in order, skip do-not-contact leads and are not planned twice', async () => {
    const o = await makeOrg();
    const [x, blocked, y] = [await add(o, { name: 'Kedai Satu' }), await add(o, { name: 'Kedai Dua' }), await add(o, { name: 'Kedai Tiga' })];
    await withOrg(o, (sql) => setStage(sql, o, blocked, 'dnc'));
    const date = addDays(klDay(), 1);
    const run = (over = {}) => withOrg(o, (sql) => scheduleVisits(sql, o, visitsBody.parse({ date, start: '09:30', every: 60, ids: [x, blocked, y], ...over })));
    const r = await run();
    expect(r.items.map((i) => i.status)).toEqual(['scheduled', 'blocked', 'scheduled']);
    expect([r.items[0]!.due_at, r.items[2]!.due_at]).toEqual([new Date(`${date}T09:30:00+08:00`).toISOString(), new Date(`${date}T10:30:00+08:00`).toISOString()]);
    expect((await run()).scheduled).toBe(0);
    expect(await withOrg(o, (sql) => sql`select kind, count(*)::int as n from follow_ups group by 1`)).toEqual([{ kind: 'visit', n: 2 }]);
    await expect(run({ date: addDays(klDay(), -1) })).rejects.toThrow('today or a later date');
    await expect(run({ start: '23:00' })).rejects.toThrow('past midnight');
    const other = await makeOrg();
    await expect(withOrg(other, (sql) => scheduleVisits(sql, other, visitsBody.parse({ date, start: '09:30', every: 60, ids: [x] })))).rejects.toThrow('no longer exists');
  });
});
