import { industryFor } from '@/lib/taxonomy';
import type { Criteria, PlaceRef } from '@/lib/query';
import { cleanUrl, socialNetwork } from '@/lib/normalize';
import { system } from '../db';
import { env } from '../env';
import { AppError } from '../errors';
import type { DiscoveryProvider, Listing } from './types';

/** OpenStreetMap tags for each of our industries: [key, value pattern]. */
const TAGS: Record<string, [string, string][]> = {
  dental: [['amenity', 'dentist'], ['healthcare', 'dentist']],
  clinic: [['amenity', 'clinic|doctors'], ['healthcare', 'clinic|doctor|physiotherapist|alternative']],
  veterinary: [['amenity', 'veterinary'], ['shop', 'pet|pet_grooming']],
  pharmacy: [['amenity', 'pharmacy']],
  restaurant: [['amenity', 'restaurant|fast_food|food_court|bar|pub']],
  catering: [['craft', 'caterer']],
  cafe: [['amenity', 'cafe'], ['shop', 'bakery|coffee']],
  beauty: [['shop', 'hairdresser|beauty|cosmetics']],
  spa: [['shop', 'massage'], ['leisure', 'spa']],
  fitness: [['leisure', 'fitness_centre|sports_centre']],
  hotel: [['tourism', 'hotel|guest_house|hostel|chalet|apartment|motel']],
  travel: [['shop', 'travel_agency'], ['office', 'travel_agent'], ['amenity', 'car_rental']],
  education: [['amenity', 'college|language_school|music_school|driving_school|training|prep_school']],
  childcare: [['amenity', 'kindergarten|childcare']],
  automotive: [['shop', 'car_repair|tyres|motorcycle_repair'], ['amenity', 'car_wash']],
  cardealer: [['shop', 'car|car_parts|motorcycle']],
  fashion: [['shop', 'clothes|shoes|jewelry|optician|tailor|boutique|bag']],
  furniture: [['shop', 'furniture|interior_decoration|kitchen|curtain|bed|lighting']],
  electronics: [['shop', 'electronics|computer|mobile_phone|hifi']],
  hardware: [['shop', 'hardware|doityourself|paint|tiles|trade']],
  gifts: [['shop', 'gift|florist|books|toys|stationery']],
  grocery: [['shop', 'supermarket|convenience|greengrocer|butcher|health_food']],
  legal: [['office', 'lawyer|notary']],
  finance: [['office', 'accountant|tax_advisor|financial']],
  realestate: [['office', 'estate_agent|property_management']],
  renovation: [['craft', 'builder|carpenter|painter|tiler|plasterer|glaziery'], ['office', 'construction_company']],
  interior: [['shop', 'interior_decoration'], ['office', 'architect|interior_design']],
  events: [['office', 'event_management'], ['craft', 'photographer'], ['shop', 'wedding|photo']],
  homeservices: [['craft', 'electrician|plumber|hvac'], ['shop', 'laundry|dry_cleaning']],
  printing: [['shop', 'copyshop|printing'], ['craft', 'signmaker|printer']],
  logistics: [['office', 'moving_company|logistics|courier']],
  entertainment: [['leisure', 'bowling_alley|escape_game|amusement_arcade'], ['amenity', 'karaoke_box|cinema']]
};
const ATTRIBUTION = '© OpenStreetMap contributors';
const LICENCE = 'ODbL-1.0';

interface Element { type: string; id: number; lat?: number; lon?: number; center?: { lat: number; lon: number }; tags?: Record<string, string>; timestamp?: string }

/** Overpass QL for one search. Exported for tests. Only our own patterns and numbers reach the query. */
export function buildQuery(c: Criteria, bbox: [number, number, number, number], limit: number) {
  const box = `(${bbox.map((n) => n.toFixed(5)).join(',')})`;
  const tags = c.industries.flatMap((i) => TAGS[i] ?? []);
  const lines = tags.map(([k, v]) => `nwr["name"]["${k}"~"^(${v})$"]${box};`);
  return `[out:json][timeout:25];(${lines.join('')});out tags center meta ${limit};`;
}

export function parseElement(e: Element): Listing | null {
  const t = e.tags ?? {};
  if (!t.name) return null;
  const [key] = ['amenity', 'shop', 'tourism', 'leisure', 'healthcare', 'craft', 'office'].filter((k) => t[k]);
  const tagIndustry = Object.entries(TAGS).find(([, list]) => list.some(([k, v]) => t[k] && new RegExp(`^(${v})$`).test(t[k])))?.[0] ?? null;
  const urls = [t.website, t['contact:website'], t.url, t['contact:facebook'], t.facebook, t['contact:instagram'], t.instagram].map((u) => (u?.startsWith('@') ? `https://www.instagram.com/${u.slice(1)}` : u)).map((u) => cleanUrl(u)).filter((u): u is string => !!u);
  const street = [t['addr:housenumber'], t['addr:street']].filter(Boolean).join(' ');
  const address = t['addr:full'] ?? ([street, t['addr:suburb'], [t['addr:postcode'], t['addr:city']].filter(Boolean).join(' ')].filter(Boolean).join(', ') || null);
  return {
    id: `${e.type}/${e.id}`, name: t.name, category: key ? t[key]! : null, industry: tagIndustry ?? industryFor(key ? t[key]! : null, t.name), address, city: t['addr:city'] ?? null, postcode: t['addr:postcode'] ?? null, state: null, district: null,
    lat: e.lat ?? e.center?.lat ?? null, lng: e.lon ?? e.center?.lon ?? null, website: urls.find((u) => !socialNetwork(u)) ?? null, email: t.email ?? t['contact:email'] ?? null, phone: (t.phone ?? t['contact:phone'])?.split(';')[0]?.trim() ?? null,
    socials: urls.filter((u) => socialNetwork(u)), rating: null, review_count: null, opening_hours: t.opening_hours ?? null, confidence: 0.7, updated_at: e.timestamp ?? null, source_url: `https://www.openstreetmap.org/${e.type}/${e.id}`, licence: LICENCE, attribution: ATTRIBUTION
  };
}

async function overpass(query: string): Promise<Element[]> {
  if (!env.overpassUrl) throw new AppError(409, 'No Overpass server is set. Add OVERPASS_URL to use live OpenStreetMap search.');
  const res = await fetch(env.overpassUrl, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded', 'user-agent': 'KODE-SCOUT/1.0' }, body: new URLSearchParams({ data: query }), signal: AbortSignal.timeout(30_000) }).catch(() => null);
  if (!res) throw new AppError(502, 'The OpenStreetMap server could not be reached.');
  if (res.status === 429 || res.status === 504) throw new AppError(503, 'The OpenStreetMap server is busy. Try again in a few minutes.');
  if (!res.ok) throw new AppError(502, `The OpenStreetMap server responded ${res.status}.`);
  return ((await res.json()) as { elements?: Element[] }).elements ?? [];
}

async function bounds(place: PlaceRef): Promise<[number, number, number, number]> {
  const [b] = await system`select st_ymin(e) as s, st_xmin(e) as w, st_ymax(e) as n, st_xmax(e) as e from (select case when geom is null then st_expand(center, 0.045) else st_envelope(geom) end as e from geo_divisions where id = ${place.id}) q`;
  return [b!.s, b!.w, b!.n, b!.e];
}

export const osm: DiscoveryProvider = {
  id: 'osm',
  name: 'OpenStreetMap',
  description: 'Community-maintained map data, queried live through an Overpass server. Often has opening hours that other sources lack.',
  policy: { licence: LICENCE, licenceUrl: 'https://www.openstreetmap.org/copyright', attribution: ATTRIBUTION, storable: true, retentionDays: null, exportAllowed: true, cost: 'Free, with fair-use limits set by the server' },
  async status() {
    return env.overpassUrl ? { available: true, detail: `Using ${new URL(env.overpassUrl).host}` } : { available: false, detail: 'Set OVERPASS_URL to an Overpass server you may use.' };
  },
  async search(c, o) {
    if (!o.place) throw new AppError(400, 'OpenStreetMap searches need a place. Add a town, district or state.');
    if (!c.industries.some((i) => TAGS[i])) throw new AppError(400, 'OpenStreetMap searches need a kind of business, such as cafes or dental clinics.');
    const all = (await overpass(buildQuery(c, await bounds(o.place), 400))).map(parseElement).filter((x): x is Listing => !!x)
      .filter((x) => (c.presence === 'website' ? x.website : c.presence === 'none_listed' ? !x.website : c.presence === 'social_only' ? !x.website && x.socials.length : true))
      .filter((x) => !c.contactable || x.phone || x.email)
      .filter((x) => !c.keyword || x.name.toLowerCase().includes(c.keyword.toLowerCase()));
    return { items: all.slice(o.offset, o.offset + o.limit), total: all.length };
  },
  async get(ids) {
    const safe = ids.map((i) => /^(node|way|relation)\/(\d+)$/.exec(i)).filter((m) => !!m);
    if (!safe.length) return [];
    return (await overpass(`[out:json][timeout:25];(${safe.map((m) => `${m[1]}(${m[2]});`).join('')});out tags center meta;`)).map(parseElement).filter((x): x is Listing => !!x);
  }
};
