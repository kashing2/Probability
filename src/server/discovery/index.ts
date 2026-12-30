import { z } from 'zod';
import { INDUSTRIES, industryById, TRADES } from '@/lib/taxonomy';
import { leftover, NEED_LABEL, parseQuery, placeCandidates, type Criteria } from '@/lib/query';
import type { DiscoveryItem, DiscoveryResult, SaveResult } from '@/lib/discovery';
import { normalizeName, parsePhone } from '@/lib/normalize';
import { scoreBusiness, recommendServices, type ScoreInput } from '@/lib/scoring';
import type { OrgSettings } from '@/lib/settings';
import { AiUnavailable, generateJson } from '../ai/gateway';
import { audit } from '../audit';
import { createBusiness, orgSettings, type BusinessInput, type SourceInput } from '../businesses';
import { system, withOrg, type Scope } from '../db';
import { badRequest, AppError } from '../errors';
import { google } from './google';
import { osm } from './osm';
import { overture } from './overture';
import { placeById, resolvePlace } from './places';
import type { DiscoveryProvider, Listing } from './types';

/** Order matters: the first available provider is the default. */
export const PROVIDERS: DiscoveryProvider[] = [overture, osm, google];
export const providerById = (id: string) => {
  const p = PROVIDERS.find((x) => x.id === id);
  if (!p) throw badRequest('Unknown data source.');
  return p;
};
export const providerList = () => Promise.all(PROVIDERS.map(async (p) => ({ id: p.id, name: p.name, description: p.description, policy: p.policy, ...(await p.status()) })));

export const criteriaSchema = z.object({
  text: z.string().max(300).default(''),
  country: z.string().length(2).default('MY'),
  industries: z.array(z.enum(INDUSTRIES.map((x) => x.id) as [string, ...string[]])).max(10).default([]),
  trades: z.array(z.enum(TRADES.map((x) => x.id) as [string, ...string[]])).max(10).default([]),
  place: z.object({ id: z.string().max(100), name: z.string(), subtype: z.string(), state: z.string().nullable() }).nullable().default(null),
  presence: z.enum(['any', 'none_listed', 'social_only', 'website']).default('any'),
  need: z.enum(['booking', 'ecommerce', 'app', 'system', 'ai', 'redesign', 'mobile']).nullable().default(null),
  keyword: z.string().max(80).default(''),
  contactable: z.boolean().default(false),
  includeChains: z.boolean().default(false)
});

/** Sentence to criteria. Rules first; a model is asked only when the rules recognise nothing and one is configured. */
export async function understand(text: string, country: string, scope: Scope): Promise<{ criteria: Criteria; language: string; engine: 'rules' | 'ai' }> {
  const p = parseQuery(text);
  const place = p.wholeCountry && !p.rest ? null : await resolvePlace(placeCandidates(p.rest), country);
  const base: Criteria = {
    text, country, industries: p.industries, trades: p.trades, place: place && { id: place.id, name: place.name, subtype: place.subtype, state: place.state }, presence: p.presence, need: p.need,
    keyword: leftover(p.rest, place?.matched ?? null), contactable: p.contactable, includeChains: false
  };
  if (p.industries.length || base.presence !== 'any' || base.need || !base.keyword) return { criteria: base, language: p.language, engine: 'rules' };
  try {
    const ai = await generateJson(scope, {
      operation: 'parse_search',
      system: `You turn a salesperson's request for businesses into search criteria for ${country}. Use only the listed industry ids. If the text is simply a business name, put it in keyword and leave the rest empty. Industries: ${INDUSTRIES.map((x) => `${x.id} (${x.label.en})`).join(', ')}.`,
      prompt: text,
      schema: z.object({ industries: z.array(z.enum(INDUSTRIES.map((x) => x.id) as [string, ...string[]])), place: z.string(), presence: z.enum(['any', 'none_listed', 'social_only', 'website']), keyword: z.string() }),
      maxTokens: 4000
    });
    if (ai?.data.industries.length) {
      const at = ai.data.place ? await resolvePlace([ai.data.place.toLowerCase()], country) : null;
      return { criteria: { ...base, industries: ai.data.industries, presence: ai.data.presence, keyword: ai.data.keyword, place: at ? { id: at.id, name: at.name, subtype: at.subtype, state: at.state } : base.place }, language: p.language, engine: 'ai' };
    }
  } catch (e) {
    if (!(e instanceof AiUnavailable)) throw e;
  }
  return { criteria: base, language: p.language, engine: 'rules' };
}

/** Things a person should know before trusting the results. */
function notes(c: Criteria, provider: DiscoveryProvider): string[] {
  const out: string[] = [];
  if (c.need === 'redesign' || c.need === 'mobile') out.push('Listings do not say how good a website is. These businesses list one; save and analyse them to find out which are outdated.');
  else if (c.need) out.push(`"${NEED_LABEL[c.need]}" is judged from the trade. Whether a business already has this is only known after its website is analysed.`);
  if (c.presence === 'none_listed' || c.presence === 'social_only') out.push('"None listed" means this source has no website for them. Some may have one. Saving and analysing looks for it first.');
  if (!provider.policy.storable) out.push(`${provider.name} results may be viewed but not stored. Saving one looks for the same business in open data and keeps that record.`);
  return out;
}

const toScoreInput = (l: Listing): ScoreInput => ({
  industry: l.industry, state: l.state, website_url: l.website, website_status: 'unknown', socials: l.socials.length, phone: l.phone, email: l.email, whatsapp_url: null,
  review_count: l.review_count, source_confidence: l.confidence, source_updated_at: l.updated_at, verified_at: null, analysis: null
});

export async function discover(scope: Scope, providerId: string, criteria: Criteria, o: { limit: number; offset: number }): Promise<Omit<DiscoveryResult, 'language' | 'engine'>> {
  const provider = providerById(providerId);
  const status = await provider.status();
  if (!status.available) throw new AppError(409, `${provider.name} is not ready. ${status.detail}`);
  // Never trust a place name sent by the browser: look the id up again.
  const place = criteria.place ? await placeById(criteria.place.id) : null;
  const c: Criteria = { ...criteria, place };
  const page = await provider.search(c, { ...o, scope, place });
  const { settings, saved } = await withOrg(scope, async (sql) => ({
    settings: await orgSettings(sql, scope),
    saved: await sql`select external_id, business_id from business_sources where provider = ${provider.id} and external_id = any(${page.items.map((x) => x.id)})`
  }));
  const savedAs = new Map(saved.map((r) => [r.external_id as string, r.business_id as string]));
  const items: DiscoveryItem[] = page.items.map((l) => {
    const s = scoreBusiness(toScoreInput(l), settings);
    return { ...l, phone: l.phone && (parsePhone(l.phone, c.country)?.display ?? l.phone), score: s.score, score_confidence: s.confidence, services: recommendServices(toScoreInput(l)), saved_as: savedAs.get(l.id) ?? null };
  }).sort((a, b) => b.score - a.score);
  return { provider: { id: provider.id, name: provider.name, policy: provider.policy }, criteria: c, notes: notes(c, provider), items, total: page.total };
}

const toInput = (l: Listing): BusinessInput => ({
  name: l.name, industry: l.industry, category: l.category, state: l.state, district: l.district, city: l.city, postcode: l.postcode, address: l.address, lat: l.lat, lng: l.lng,
  website_url: l.website, email: l.email, phone: l.phone, socials: l.socials, rating: l.rating, review_count: l.review_count, opening_hours: l.opening_hours, source_confidence: l.confidence
});
const toSource = (l: Listing, p: DiscoveryProvider): SourceInput => ({
  provider: p.id, external_id: l.id, source_url: l.source_url, license: l.licence, attribution: l.attribution, updated_at: l.updated_at,
  fields: p.policy.storable ? { name: l.name, category: l.category, address: l.address, phone: l.phone, email: l.email, website: l.website, socials: l.socials, confidence: l.confidence } : {},
  expires_at: p.policy.retentionDays ? new Date(Date.now() + p.policy.retentionDays * 864e5).toISOString() : null
});

/** Finds the open-data listing for a business seen in a source we may not store. */
async function openEquivalent(l: Listing): Promise<string | null> {
  if (l.lat == null || l.lng == null) return null;
  const [r] = await system`select id from open_places where geom && st_expand(st_setsrid(st_makepoint(${l.lng}, ${l.lat}), 4326), 0.004) and similarity(name_norm, ${normalizeName(l.name)}) > 0.45
    order by similarity(name_norm, ${normalizeName(l.name)}) desc, st_distancesphere(geom, st_setsrid(st_makepoint(${l.lng}, ${l.lat}), 4326)) limit 1`;
  return r?.id ?? null;
}

export async function saveListings(scope: Scope, providerId: string, ids: string[], o: { assignTo?: string | null; settings?: OrgSettings; via?: string } = {}): Promise<SaveResult> {
  const provider = providerById(providerId);
  let from = provider;
  let listings = await provider.get(ids, scope);
  const skipped: SaveResult['skipped'] = [];
  const extra = new Map<string, Listing>();
  if (!provider.policy.storable) {
    const matched: string[] = [];
    for (const l of listings) {
      const id = await openEquivalent(l);
      if (id) {
        matched.push(id);
        extra.set(id, l);
      } else skipped.push({ id: l.id, name: l.name, reason: `${provider.name} does not allow its listing to be stored and open data has no match. Add it by hand from the business's own channels.` });
    }
    from = overture;
    listings = matched.length ? await overture.get(matched, scope) : [];
  }
  const items: SaveResult['items'] = [];
  // Small batches keep each transaction short. A failure leaves earlier batches saved, and saving again is harmless.
  for (let k = 0; k < listings.length; k += 25) {
    await withOrg(scope, async (sql) => {
      const settings = o.settings ?? (await orgSettings(sql, scope));
      for (const l of listings.slice(k, k + 25)) {
        const r = await createBusiness(sql, scope, toInput(l), toSource(l, from), { settings, assignTo: o.assignTo });
        const seen = extra.get(l.id);
        if (seen) await sql`insert into business_sources (org_id, business_id, provider, external_id, license, attribution) values (${scope.orgId}, ${r.id}, ${provider.id}, ${seen.id}, ${seen.licence}, ${seen.attribution}) on conflict do nothing`;
        items.push({ id: r.id, listing: l.id, name: l.name, status: r.status, duplicates: r.duplicates.length });
      }
    });
  }
  const created = items.filter((x) => x.status === 'created').length;
  await withOrg(scope, (sql) => audit(sql, scope, 'leads.saved', 'business', undefined, { provider: provider.id, created, matched: items.length - created, via: o.via ?? 'discover' }));
  return { created, matched: items.length - created, items, skipped };
}

export const industryLabel = (id: string) => industryById.get(id)?.label.en ?? id;
