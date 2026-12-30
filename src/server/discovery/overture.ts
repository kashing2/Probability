import { INDUSTRIES, industryById, industryFor, tradeById } from '@/lib/taxonomy';
import type { Criteria } from '@/lib/query';
import { normalizeName } from '@/lib/normalize';
import { system } from '../db';
import type { DiscoveryProvider, Listing } from './types';

const LICENCE_URL = 'https://docs.overturemaps.org/attribution/';

const toListing = (r: Record<string, any>): Listing => { // eslint-disable-line @typescript-eslint/no-explicit-any -- database row
  const src = (r.sources as { dataset: string; license: string }[]) ?? [];
  return {
    id: r.id, name: r.name, category: r.category, industry: industryFor(r.category, r.name), address: r.address, city: r.locality, postcode: r.postcode, state: r.state, district: r.district,
    lat: r.lat, lng: r.lng, website: r.websites[0] ?? null, email: r.emails[0] ?? null, phone: r.phones[0] ?? null, socials: r.socials, rating: null, review_count: null, opening_hours: null,
    confidence: r.confidence, updated_at: r.source_updated_at ? new Date(r.source_updated_at).toISOString() : null, source_url: r.socials[0] ?? r.websites[0] ?? null,
    licence: [...new Set(src.map((s) => s.license))].join(', ') || 'CDLA-Permissive-2.0', attribution: `Overture Maps Foundation${src.length ? ` (${[...new Set(src.map((s) => s.dataset))].join(', ')})` : ''}`
  };
};
const columns = () => system`id, name, category, websites, emails, phones, socials, address, locality, postcode, state, district, confidence, sources, source_updated_at, st_x(geom) as lng, st_y(geom) as lat`;

/** An unfinished query is thenable, so an async function that returned one bare would run it. */
type Part = { sql: ReturnType<typeof system> };

/** Area condition: the boundary when the source has one, otherwise a radius that grows with the town's population. */
async function area(placeId: string): Promise<Part> {
  const [p] = await system`select subtype, state, geom is not null as has_area, population from geo_divisions where id = ${placeId}`;
  if (!p) return { sql: system`` };
  if (p.subtype === 'region') return { sql: system`and p.state = ${p.state}` };
  if (p.has_area && p.subtype !== 'neighborhood' && p.subtype !== 'microhood') return { sql: system`and st_intersects(p.geom, (select geom from geo_divisions where id = ${placeId}))` };
  const base = p.subtype === 'locality' ? 5 : p.subtype === 'macrohood' ? 4 : 2.5;
  const km = p.population ? Math.min(14, Math.max(base, Math.sqrt(p.population) / 70)) : base;
  return { sql: system`and st_dwithin(p.geom::geography, (select center::geography from geo_divisions where id = ${placeId}), ${km * 1000}) and p.geom && st_expand((select center from geo_divisions where id = ${placeId}), ${km / 100})` };
}

async function conditions(c: Criteria): Promise<Part> {
  const trades = c.trades.map((x) => tradeById.get(x)).filter((x) => !!x);
  const narrowed = new Set(trades.map((x) => x.industry));
  const wanted = [...trades, ...c.industries.filter((x) => !narrowed.has(x)).map((x) => industryById.get(x)).filter((x) => !!x)];
  // Without a named trade, search every industry we can serve, or those that take bookings or sell goods.
  const pool = wanted.length ? wanted : INDUSTRIES.filter((x) => (c.need === 'booking' ? x.booking : c.need === 'ecommerce' ? x.retail : true));
  const cats = pool.flatMap((x) => x.categories);
  const pattern = wanted.map((x) => x.namePattern).filter(Boolean).join('|');
  const kw = normalizeName(c.keyword);
  const inArea = c.place ? (await area(c.place.id)).sql : system``;
  return { sql: system`p.country = ${c.country} and p.confidence >= 0.5
    ${pattern ? system`and (p.category = any(${cats}) or p.name ~* ${pattern})` : system`and p.category = any(${cats})`}
    ${inArea}
    ${c.presence === 'none_listed' ? system`and p.presence <> 'website'` : c.presence === 'social_only' ? system`and p.presence = 'social_only'` : c.presence === 'website' ? system`and p.presence = 'website'` : system``}
    ${c.contactable ? system`and (p.phones <> '{}' or p.emails <> '{}')` : system``}
    ${c.includeChains ? system`` : system`and p.brand is null`}
    ${kw ? system`and p.name_norm like ${`%${kw.replace(/[%_\\]/g, '')}%`}` : system``}` };
}

export const overture: DiscoveryProvider = {
  id: 'overture',
  name: 'Open business listings',
  description: 'Overture Maps places: open data published by Meta, Microsoft, Foursquare and others, refreshed monthly. Stored in your own database, so searches are free and private.',
  policy: { licence: 'CDLA-Permissive-2.0, Apache-2.0, CC0', licenceUrl: LICENCE_URL, attribution: 'Overture Maps Foundation', storable: true, retentionDays: null, exportAllowed: true, cost: 'Free' },
  async status() {
    const [s] = await system`select release, rows, finished_at from dataset_syncs where dataset = 'overture' and status = 'succeeded' and rows > 0 order by id desc limit 1`;
    return s ? { available: true, detail: `${Number(s.rows).toLocaleString('en-MY')} listings, release ${s.release}` } : { available: false, detail: 'No listings loaded yet. Run "npm run data:sync" or update the listings in Settings.' };
  },
  async search(c, o) {
    const where = (await conditions(c)).sql;
    // Reachable businesses the source is sure about come first. The final order uses the full score, computed by the caller.
    const [items, count] = await Promise.all([
      system`select ${columns()} from open_places p where ${where}
        order by (case p.presence when 'website' then 0 else 0.25 end) + (case when p.phones <> '{}' then 0.3 else 0 end) + p.confidence * 0.6 desc, p.id limit ${o.limit} offset ${o.offset}`,
      system`select count(*)::int as n from open_places p where ${where}`
    ]);
    return { items: items.map(toListing), total: count[0]!.n };
  },
  async get(ids) {
    return (await system`select ${columns()} from open_places p where id = any(${ids})`).map(toListing);
  }
};
