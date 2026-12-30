import { industryFor, industryById, tradeById } from '@/lib/taxonomy';
import type { Criteria } from '@/lib/query';
import { recordUsage } from '../ai/gateway';
import { system, withOrg, type Scope } from '../db';
import { env } from '../env';
import { AppError } from '../errors';
import type { DiscoveryProvider, Listing } from './types';

/**
 * Google Places API (New). Official API only, never the website.
 * Google's terms allow keeping place ids but not building a database from its other content, so results are shown
 * live with attribution, and saving one stores its id plus whatever our open data knows about the same business.
 */
const BASE = 'https://places.googleapis.com/v1';
const FIELDS = ['id', 'displayName', 'formattedAddress', 'location', 'primaryType', 'websiteUri', 'nationalPhoneNumber', 'rating', 'userRatingCount', 'businessStatus', 'googleMapsUri'];
/** USD per call for a text search that asks for contact details. An estimate for the usage page; Google's invoice is what counts. */
const COST = 0.035;

interface Place {
  id: string; displayName?: { text: string }; formattedAddress?: string; location?: { latitude: number; longitude: number }; primaryType?: string; websiteUri?: string;
  nationalPhoneNumber?: string; rating?: number; userRatingCount?: number; businessStatus?: string; googleMapsUri?: string;
}
export const parsePlace = (p: Place): Listing => ({
  id: p.id, name: p.displayName?.text ?? 'Unnamed place', category: p.primaryType ?? null, industry: industryFor(p.primaryType ?? null, p.displayName?.text ?? ''), address: p.formattedAddress ?? null, city: null, postcode: null, state: null, district: null,
  lat: p.location?.latitude ?? null, lng: p.location?.longitude ?? null, website: p.websiteUri ?? null, email: null, phone: p.nationalPhoneNumber ?? null, socials: [], rating: p.rating ?? null, review_count: p.userRatingCount ?? null, opening_hours: null,
  confidence: 0.9, updated_at: null, source_url: p.googleMapsUri ?? null, licence: 'Google Maps Platform terms', attribution: 'Google Maps'
});

const usedToday = (scope: Scope) => withOrg(scope, async (sql) => (await sql`select count(*)::int as n from usage_events where provider = 'google_places' and at >= date_trunc('day', now())`)[0]!.n as number);

async function call<T>(scope: Scope, operation: string, path: string, mask: string, body?: object): Promise<T> {
  const key = env.googlePlacesKey;
  if (!key) throw new AppError(409, 'No Google Places key is set.');
  if ((await usedToday(scope)) >= env.googleDailyLimit) throw new AppError(429, `Today's limit of ${env.googleDailyLimit} Google Places calls is used up. It resets at midnight UTC.`);
  // Recorded before the call: a request that times out may still be billed.
  await recordUsage(scope, { provider: 'google_places', operation, units: { calls: 1 }, costUsd: COST });
  const res = await fetch(`${BASE}${path}`, { method: body ? 'POST' : 'GET', headers: { 'content-type': 'application/json', 'x-goog-api-key': key, 'x-goog-fieldmask': mask }, body: body && JSON.stringify(body), signal: AbortSignal.timeout(15_000) }).catch(() => null);
  if (!res) throw new AppError(502, 'Google Places could not be reached.');
  if (res.status === 429) throw new AppError(503, 'Google Places is limiting requests. Try again later.');
  if (res.status === 401 || res.status === 403) throw new AppError(502, 'Google Places refused the key. Check that Places API (New) is enabled for it.');
  if (!res.ok) throw new AppError(502, `Google Places responded ${res.status}.`);
  return (await res.json()) as T;
}

export const textFor = (c: Criteria) => {
  const what = c.trades.length ? c.trades.map((t) => tradeById.get(t)?.label) : c.industries.map((i) => industryById.get(i)?.label.en);
  return [c.keyword, what.filter(Boolean).join(' or ') || 'businesses', c.place ? `in ${c.place.name}` : ''].filter(Boolean).join(' ');
};

export const google: DiscoveryProvider = {
  id: 'google_places',
  name: 'Google Places',
  description: 'Live results from the official Google Places API, with ratings and review counts. Each search costs money and counts towards a daily limit.',
  policy: {
    licence: 'Google Maps Platform Terms of Service', licenceUrl: 'https://cloud.google.com/maps-platform/terms', attribution: 'Google Maps', storable: false, retentionDays: 30, exportAllowed: false,
    cost: `About USD ${COST} per search`
  },
  async status() {
    return env.googlePlacesKey ? { available: true, detail: `Key set, up to ${env.googleDailyLimit} calls a day` } : { available: false, detail: 'Set GOOGLE_PLACES_API_KEY to a key with Places API (New) enabled.' };
  },
  async search(c, o) {
    if (o.offset > 0) return { items: [], total: null };
    const [p] = o.place ? await system`select st_y(center) as lat, st_x(center) as lng from geo_divisions where id = ${o.place.id}` : [];
    const r = await call<{ places?: Place[] }>(o.scope, 'text_search', '/places:searchText', FIELDS.map((f) => `places.${f}`).join(','), {
      textQuery: textFor(c), pageSize: 20, regionCode: c.country, languageCode: 'en', ...(p ? { locationBias: { circle: { center: { latitude: p.lat, longitude: p.lng }, radius: 25_000 } } } : {})
    });
    const items = (r.places ?? []).filter((x) => !x.businessStatus || x.businessStatus === 'OPERATIONAL').map(parsePlace)
      .filter((x) => (c.presence === 'website' ? !!x.website : c.presence === 'any' ? true : !x.website)).filter((x) => !c.contactable || !!x.phone);
    return { items, total: null };
  },
  async get(ids, scope) {
    const out: Listing[] = [];
    for (const id of ids) if (/^[\w-]{10,300}$/.test(id)) out.push(parsePlace(await call<Place>(scope, 'place_details', `/places/${id}`, FIELDS.join(','))));
    return out;
  }
};
