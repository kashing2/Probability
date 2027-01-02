import type { Business } from '@/lib/types';
import type { AnalysisScores, Finding } from '@/lib/intel';
import { CATALOGUE } from '@/lib/catalogue';
import { cleanEmail, cleanUrl, domainOf, isFreeMail, isHostedProfile, normalizeName, parsePhone, socialNetwork } from '@/lib/normalize';
import { recommendServices, scoreBusiness } from '@/lib/scoring';
import { readSettings, type OrgSettings } from '@/lib/settings';
import { STAGE_IDS, type StageId, type WebsiteStatus } from '@/lib/stages';
import { industryFor } from '@/lib/taxonomy';
import { audit } from './audit';
import { json, type Scope, type Tx } from './db';
import { badRequest, notFound } from './errors';

/* ---------- reading ---------- */

const listColumns = (sql: Tx) => sql`
  b.id, b.name, b.trading_name, b.industry, b.category, b.country, b.state, b.city, b.district, b.postcode, b.address,
  st_y(b.geom) as lat, st_x(b.geom) as lng, b.website_url, b.website_domain, b.email, b.phone, b.whatsapp_url, b.socials, b.rating::float8 as rating, b.review_count,
  b.website_status, b.website_checked_at, b.digital_maturity, b.opportunity_score, b.score_confidence, b.recommended_services, b.scope_low, b.scope_high,
  b.stage, b.stage_changed_at, b.board_position, b.lost_reason, b.assigned_to, b.tags, b.do_not_contact, b.acquisition_source, b.is_sample,
  b.discovered_at, b.verified_at, b.updated_at`;

export interface BusinessFilters {
  q?: string;
  industry?: string[];
  state?: string[];
  stage?: string[];
  website_status?: string[];
  source?: string[];
  tag?: string[];
  min_score?: number;
  max_score?: number;
  min_confidence?: number;
  /** A user id, "me" or "none". */
  assigned?: string;
  bbox?: [number, number, number, number];
  has?: ('phone' | 'email' | 'website' | 'follow_up')[];
  sort?: 'score' | 'recent' | 'name' | 'stage' | 'updated' | 'value' | 'follow_up' | 'contact';
  /** Reverses the natural order of `sort`. */
  dir?: 'asc' | 'desc';
  limit?: number;
  offset?: number;
}

export function businessWhere(sql: Tx, f: BusinessFilters, scope: Scope) {
  const q = f.q?.trim();
  const like = q ? `%${q.replace(/[%_\\]/g, '\\$&')}%` : '';
  const any = (v?: string[]) => (v?.length ? v : null);
  return sql`b.merged_into is null
    ${q ? sql`and (b.name ilike ${like} or b.trading_name ilike ${like} or b.website_domain ilike ${like} or b.city ilike ${like} or b.address ilike ${like} or b.phone_norm like ${`%${q.replace(/\D/g, '') || '~'}%`} or b.name_norm % ${normalizeName(q)})` : sql``}
    ${any(f.industry) ? sql`and b.industry = any(${f.industry!})` : sql``}
    ${any(f.state) ? sql`and b.state = any(${f.state!})` : sql``}
    ${any(f.stage) ? sql`and b.stage = any(${f.stage!})` : sql``}
    ${any(f.website_status) ? sql`and b.website_status = any(${f.website_status!})` : sql``}
    ${any(f.source) ? sql`and b.acquisition_source = any(${f.source!})` : sql``}
    ${any(f.tag) ? sql`and b.tags && ${f.tag!}` : sql``}
    ${f.min_score != null ? sql`and b.opportunity_score >= ${f.min_score}` : sql``}
    ${f.max_score != null ? sql`and b.opportunity_score <= ${f.max_score}` : sql``}
    ${f.min_confidence ? sql`and b.score_confidence >= ${f.min_confidence}` : sql``}
    ${f.assigned === 'none' ? sql`and b.assigned_to is null` : f.assigned === 'me' ? sql`and b.assigned_to = ${scope.userId}` : f.assigned ? sql`and b.assigned_to = ${f.assigned}` : sql``}
    ${f.bbox ? sql`and b.geom && st_makeenvelope(${f.bbox[0]}, ${f.bbox[1]}, ${f.bbox[2]}, ${f.bbox[3]}, 4326)` : sql``}
    ${f.has?.includes('phone') ? sql`and b.phone is not null` : sql``}
    ${f.has?.includes('email') ? sql`and b.email is not null` : sql``}
    ${f.has?.includes('website') ? sql`and b.website_url is not null` : sql``}
    ${f.has?.includes('follow_up') ? sql`and exists (select 1 from follow_ups f where f.business_id = b.id and f.done_at is null)` : sql``}`;
}

export async function listBusinesses(sql: Tx, scope: Scope, f: BusinessFilters): Promise<{ items: Business[]; total: number }> {
  const where = businessWhere(sql, f, scope);
  // Natural order first: best score, newest, A to Z, highest value, soonest follow-up. Empty values always come last.
  const by = (natural: 'asc' | 'desc') => ((f.dir ?? natural) === 'asc' ? sql`asc nulls last` : sql`desc nulls last`);
  const order = {
    score: sql`b.opportunity_score ${by('desc')}, b.score_confidence desc nulls last, b.id`,
    recent: sql`b.discovered_at ${by('desc')}, b.id`,
    updated: sql`b.updated_at ${by('desc')}, b.id`,
    name: sql`lower(b.name) ${by('asc')}, b.id`,
    stage: sql`array_position(${STAGE_IDS as unknown as string[]}::text[], b.stage) ${by('asc')}, b.board_position, b.id`,
    value: sql`open_value ${by('desc')}, b.id`,
    follow_up: sql`next_follow_up ${by('asc')}, b.id`,
    contact: sql`last_contact_at ${by('desc')}, b.id`
  }[f.sort ?? 'score'];
  const items = await sql`
    select ${listColumns(sql)},
      (select coalesce(sum(d.value), 0)::float8 from deals d where d.business_id = b.id and d.status = 'open') as open_value,
      (select min(f.due_at) from follow_ups f where f.business_id = b.id and f.done_at is null) as next_follow_up,
      (select max(a.at) from activities a where a.business_id = b.id and a.direction is not null) as last_contact_at
    from businesses b where ${where} order by ${order} limit ${Math.min(f.limit ?? 50, 1000)} offset ${f.offset ?? 0}`;
  const [c] = await sql`select count(*)::int as n from businesses b where ${where}`;
  return { items: items as unknown as Business[], total: c!.n };
}

export async function getBusiness(sql: Tx, id: string): Promise<Business> {
  const [b] = await sql`select ${listColumns(sql)}, b.score_breakdown, b.website_checks, b.opening_hours, b.dnc_reason, b.source_confidence, b.retain_until, b.merged_into,
      (select coalesce(sum(d.value), 0)::float8 from deals d where d.business_id = b.id and d.status = 'open') as open_value
    from businesses b where b.id = ${id}`;
  if (!b) throw notFound('Business');
  return b as unknown as Business;
}

export async function orgSettings(sql: Tx, scope: Scope): Promise<OrgSettings> {
  const [r] = await sql`select settings from organizations where id = ${scope.orgId}`;
  return readSettings(r?.settings);
}

/* ---------- writing ---------- */

export interface BusinessInput {
  name: string;
  trading_name?: string | null;
  industry?: string | null;
  category?: string | null;
  country?: string;
  state?: string | null;
  city?: string | null;
  district?: string | null;
  postcode?: string | null;
  address?: string | null;
  lat?: number | null;
  lng?: number | null;
  website_url?: string | null;
  email?: string | null;
  phone?: string | null;
  whatsapp_url?: string | null;
  socials?: string[];
  rating?: number | null;
  review_count?: number | null;
  opening_hours?: string | null;
  tags?: string[];
  source_confidence?: number | null;
  is_sample?: boolean;
}
export interface SourceInput {
  provider: string;
  external_id?: string | null;
  source_url?: string | null;
  license?: string | null;
  attribution?: string | null;
  fields?: object;
  /** Date the source last changed the record. */
  updated_at?: string | null;
  expires_at?: string | null;
}

/** Cleans input and derives the matching keys. Values that fail validation are dropped, never guessed. */
export function normalizeInput(i: BusinessInput) {
  const country = i.country ?? 'MY';
  const rawUrl = cleanUrl(i.website_url);
  const profile = rawUrl && isHostedProfile(rawUrl) ? rawUrl : null;
  const website = profile ? null : rawUrl;
  const phone = parsePhone(i.phone, country);
  const socials = new Map<string, { network: string; url: string }>();
  for (const s of [...(i.socials ?? []), ...(profile ? [profile] : [])]) {
    const u = cleanUrl(s);
    const network = u && socialNetwork(u);
    if (u && network) socials.set(u, { network, url: u });
  }
  const wa = cleanUrl(i.whatsapp_url);
  return {
    name: i.name.replace(/\s+/g, ' ').trim().slice(0, 300),
    trading_name: i.trading_name?.trim() || null,
    name_norm: normalizeName(i.name),
    industry: i.industry || industryFor(i.category, i.name),
    category: i.category || null,
    country, state: i.state || null, city: i.city?.trim() || null, district: i.district || null, postcode: i.postcode?.trim() || null, address: i.address?.trim() || null,
    website_url: website, website_domain: domainOf(website),
    email: cleanEmail(i.email), phone: phone?.display ?? null, phone_norm: phone?.e164 ?? null,
    whatsapp_url: wa && /(^|\.)(wa\.me|whatsapp\.com|wasap\.my)$/.test(new URL(wa).hostname) ? wa : null,
    socials: [...socials.values()],
    rating: i.rating ?? null, review_count: i.review_count ?? null, opening_hours: i.opening_hours || null,
    tags: [...new Set((i.tags ?? []).map((t) => t.trim()).filter(Boolean))],
    source_confidence: i.source_confidence ?? null, is_sample: !!i.is_sample
  };
}
type Clean = ReturnType<typeof normalizeInput>;

export interface DuplicateMatch {
  id: string;
  name: string;
  score: number;
  reasons: string[];
  /** Same company at another address: keep both. */
  branch: boolean;
}

/** Pure comparison, exported for tests. `similarity` is trigram similarity of the normalised names. */
export function compareRecords(
  a: { website_domain: string | null; phone_norm: string | null; email: string | null; postcode: string | null },
  b: { website_domain: string | null; phone_norm: string | null; email: string | null; postcode: string | null },
  similarity: number, metres: number | null
): { score: number; reasons: string[]; branch: boolean } {
  const reasons: string[] = [];
  const domain = !!a.website_domain && a.website_domain === b.website_domain;
  const phone = !!a.phone_norm && a.phone_norm === b.phone_norm;
  const email = !!a.email && a.email === b.email && !isFreeMail(a.email);
  const near = metres !== null && metres < 250;
  const far = metres !== null && metres > 1000;
  const samePost = !!a.postcode && a.postcode === b.postcode;
  if (domain) reasons.push('same website domain');
  if (phone) reasons.push('same phone number');
  if (email) reasons.push('same email address');
  if (similarity >= 0.6) reasons.push(similarity >= 0.95 ? 'same name' : 'similar name');
  if (near) reasons.push(`${Math.round(metres!)} m apart`);
  else if (samePost) reasons.push('same postcode');
  let score = 1 - (1 - (domain ? 0.6 : 0)) * (1 - (phone ? 0.65 : 0)) * (1 - (email ? 0.5 : 0)) * (1 - (similarity >= 0.6 ? similarity * 0.6 : 0)) * (1 - (near ? 0.5 : samePost && !far ? 0.25 : 0));
  if (similarity < 0.3 && !domain && !email) score *= 0.6; // a shared phone alone is often a shopping lot or agent
  const branch = far && similarity >= 0.6 && (domain || email || similarity >= 0.85) && !phone;
  if (branch) reasons.push(`${(metres! / 1000).toFixed(1)} km apart, probably another branch`);
  return { score: Math.round((branch ? Math.min(score, 0.6) : score) * 100) / 100, reasons, branch };
}

export async function findDuplicates(sql: Tx, c: Clean & { lat?: number | null; lng?: number | null }, excludeId?: string): Promise<DuplicateMatch[]> {
  const pt = c.lat != null && c.lng != null ? sql`st_setsrid(st_makepoint(${c.lng}, ${c.lat}), 4326)` : sql`null::geometry`;
  const same = (col: string, v: string | null) => (v ? sql`union select id from businesses where ${sql(col)} = ${v}` : sql``);
  const rows = await sql`
    with hit as (select similar_businesses(${c.name_norm}) as id ${same('website_domain', c.website_domain)} ${same('phone_norm', c.phone_norm)} ${same('email', c.email)})
    select b.id, b.name, b.website_domain, b.phone_norm, b.email, b.postcode, similarity(b.name_norm, ${c.name_norm}) as sim, st_distancesphere(b.geom, ${pt}) as metres
    from hit join businesses b on b.id = hit.id
    where b.merged_into is null ${excludeId ? sql`and b.id <> ${excludeId}` : sql``}
    order by sim desc limit 25`;
  return rows
    .map((r) => ({ id: r.id as string, name: r.name as string, ...compareRecords(c, r as never, r.sim, r.metres) }))
    .filter((d) => d.score >= 0.55 || d.branch)
    .sort((x, y) => y.score - x.score);
}

const SAME = 0.8;

export interface CreateResult {
  id: string;
  status: 'created' | 'matched';
  duplicates: DuplicateMatch[];
}

/**
 * Adds a business, or attaches the source to an existing record when it is clearly the same one.
 * Uncertain matches are created and listed for a person to decide.
 */
export async function createBusiness(sql: Tx, scope: Scope, input: BusinessInput, source: SourceInput, o: { stage?: StageId; assignTo?: string | null; settings?: OrgSettings } = {}): Promise<CreateResult> {
  const c = normalizeInput(input);
  if (!c.name || !c.name_norm) throw badRequest('A business needs a name.');
  const known = source.external_id
    ? (await sql`select business_id from business_sources where provider = ${source.provider} and external_id = ${source.external_id}`)[0]
    : undefined;
  const dups = known ? [] : await findDuplicates(sql, { ...c, lat: input.lat, lng: input.lng });
  const same = known ? (known.business_id as string) : dups.find((d) => d.score >= SAME && !d.branch)?.id;
  if (same) {
    await fillGaps(sql, same, c, input);
    await addSource(sql, scope, same, source);
    await rescore(sql, scope, same, o.settings);
    return { id: same, status: 'matched', duplicates: [] };
  }
  const suppressed = await isSuppressed(sql, c);
  const [row] = await sql`insert into businesses ${sql({
    ...c, socials: sql.json(json(c.socials)) as never, org_id: scope.orgId, created_by: scope.userId, acquisition_source: source.provider,
    stage: suppressed ? 'dnc' : (o.stage ?? 'discovered'), do_not_contact: !!suppressed, dnc_reason: suppressed ?? null, assigned_to: o.assignTo ?? null,
    retain_until: source.expires_at ?? null, board_position: Date.now() / 1000
  })} returning id`;
  const id = row!.id as string;
  if (input.lat != null && input.lng != null) await setLocation(sql, id, input.lat, input.lng, !!(c.state && c.district));
  await addSource(sql, scope, id, source);
  for (const d of dups) {
    const [x, y] = [id, d.id].sort() as [string, string];
    await sql`insert into duplicate_candidates (org_id, a_id, b_id, score, reasons, status) values (${scope.orgId}, ${x}, ${y}, ${d.score}, ${d.reasons}, ${d.branch ? 'branch' : 'open'}) on conflict do nothing`;
  }
  await rescore(sql, scope, id, o.settings);
  return { id, status: 'created', duplicates: dups };
}

/** Stores coordinates and, unless already known, derives state and district from boundaries. */
export async function setLocation(sql: Tx, id: string, lat: number, lng: number, haveArea = false) {
  await sql`update businesses set geom = st_setsrid(st_makepoint(${lng}, ${lat}), 4326) where id = ${id}`;
  if (!haveArea)
    await sql`update businesses b set
      state = coalesce(b.state, (select state from geo_divisions g where g.subtype = 'region' and g.country = b.country and st_intersects(g.geom, b.geom) limit 1)),
      district = coalesce(b.district, (select name from geo_divisions g where g.subtype = 'county' and g.country = b.country and st_intersects(g.geom, b.geom) limit 1))
      where b.id = ${id}`;
}

async function fillGaps(sql: Tx, id: string, c: Clean, input: BusinessInput) {
  await sql`update businesses set
    website_url = coalesce(website_url, ${c.website_url}), website_domain = coalesce(website_domain, ${c.website_domain}), email = coalesce(email, ${c.email}),
    phone = coalesce(phone, ${c.phone}), phone_norm = coalesce(phone_norm, ${c.phone_norm}), whatsapp_url = coalesce(whatsapp_url, ${c.whatsapp_url}),
    address = coalesce(address, ${c.address}), city = coalesce(city, ${c.city}), postcode = coalesce(postcode, ${c.postcode}), state = coalesce(state, ${c.state}),
    industry = coalesce(industry, ${c.industry}), category = coalesce(category, ${c.category}), opening_hours = coalesce(opening_hours, ${c.opening_hours}),
    rating = coalesce(rating, ${c.rating}), review_count = coalesce(review_count, ${c.review_count}), source_confidence = greatest(source_confidence, ${c.source_confidence}::real),
    socials = case when jsonb_array_length(socials) = 0 then ${sql.json(json(c.socials))} else socials end,
    tags = (select coalesce(array_agg(distinct t), '{}') from unnest(tags || ${c.tags}::text[]) t)
    where id = ${id}`;
  if (input.lat != null && input.lng != null) {
    const [r] = await sql`select geom is null as missing from businesses where id = ${id}`;
    if (r?.missing) await setLocation(sql, id, input.lat, input.lng);
  }
}

export async function addSource(sql: Tx, scope: Scope, businessId: string, s: SourceInput) {
  const row = {
    org_id: scope.orgId, business_id: businessId, provider: s.provider, external_id: s.external_id ?? null, source_url: s.source_url ?? null, license: s.license ?? null,
    attribution: s.attribution ?? null, fields: sql.json(json({ ...(s.fields ?? {}), updated_at: s.updated_at ?? null })) as never, expires_at: s.expires_at ?? null
  };
  if (s.external_id)
    await sql`insert into business_sources ${sql(row)} on conflict (org_id, provider, external_id) where external_id is not null
      do update set fields = excluded.fields, source_url = excluded.source_url, retrieved_at = now(), expires_at = excluded.expires_at`;
  else await sql`insert into business_sources ${sql(row)}`;
}

/** Returns the reason when any contact detail is on the suppression list. */
export async function isSuppressed(sql: Tx, c: { phone_norm: string | null; email: string | null; website_domain: string | null }): Promise<string | null> {
  const [r] = await sql`select coalesce(reason, 'On the suppression list') as reason from suppressions where (kind = 'phone' and value = ${c.phone_norm}) or (kind = 'email' and value = ${c.email}) or (kind = 'domain' and value = ${c.website_domain}) limit 1`;
  return r?.reason ?? null;
}

/** Recomputes score, confidence, recommended services and price range from stored evidence. */
export async function rescore(sql: Tx, scope: Scope, id: string, settings?: OrgSettings) {
  const s = settings ?? (await orgSettings(sql, scope));
  const [b] = await sql`select b.industry, b.state, b.website_url, b.website_status, jsonb_array_length(b.socials) as socials, b.phone, b.email, b.whatsapp_url, b.review_count, b.source_confidence, b.verified_at,
      (select max(x.fields->>'updated_at') from business_sources x where x.business_id = b.id) as source_updated_at
    from businesses b where b.id = ${id}`;
  if (!b) return;
  const [a] = await sql`select scores, findings, finished_at from site_analyses where business_id = ${id} and status = 'done' and site_status = 'verified' order by created_at desc limit 1`;
  const [last] = await sql`select site_status, findings from site_analyses where business_id = ${id} and status = 'done' and site_status <> 'unknown' order by created_at desc limit 1`;
  const parked = last?.site_status === 'unavailable' ? ((last.findings as Finding[]).find((f) => f.id === 'parked' && f.status === 'fail')?.detail ?? null) : null;
  const input = {
    parked,
    ...(b as unknown as { industry: string | null; state: string | null; website_url: string | null; website_status: WebsiteStatus; socials: number; phone: string | null; email: string | null; whatsapp_url: string | null; review_count: number | null; source_confidence: number | null; source_updated_at: string | null }),
    verified_at: b.verified_at ? new Date(b.verified_at).toISOString() : null,
    analysis: a ? { scores: a.scores as AnalysisScores, findings: a.findings as Finding[], finished_at: a.finished_at ? new Date(a.finished_at).toISOString() : null } : null
  };
  const r = scoreBusiness(input, s);
  const services = recommendServices(input);
  const items = services.map((x) => CATALOGUE.find((i) => i.service === x && i.id !== (services.length > 1 && x === 'website' ? 'landing' : ''))).filter((x) => !!x);
  const main = items[0];
  const price = (i: (typeof CATALOGUE)[number]) => s.priceOverrides[i.id] ?? i;
  await sql`update businesses set opportunity_score = ${r.score}, score_confidence = ${r.confidence}, score_breakdown = ${sql.json(json(r))}, scored_at = now(), recommended_services = ${services},
    scope_low = ${main ? price(main).low : null}, scope_high = ${main ? Math.max(...items.slice(0, 2).map((i) => price(i!).high)) : null} where id = ${id}`;
  return r;
}

/** Moves a lead, keeps deals in step and writes the timeline. */
export async function setStage(sql: Tx, scope: Scope, id: string, to: StageId, o: { lostReason?: string | null; position?: number; clearContacts?: boolean } = {}) {
  const [b] = await sql`select stage, name, phone_norm, email, website_domain from businesses where id = ${id} and merged_into is null for update`;
  if (!b) throw notFound('Business');
  if (o.position !== undefined) await sql`update businesses set board_position = ${o.position} where id = ${id}`;
  if (b.stage === to) return;
  if (to === 'lost' && !o.lostReason) throw badRequest('Choose a reason before marking a lead as lost.');
  await sql`update businesses set stage = ${to}, stage_changed_at = now(), lost_reason = ${to === 'lost' ? o.lostReason! : null},
    do_not_contact = ${to === 'dnc'}, dnc_reason = case when ${to === 'dnc'} then coalesce(dnc_reason, 'Marked by the team') else null end where id = ${id}`;
  if (to === 'won') await sql`update deals set status = 'won', closed_at = now() where business_id = ${id} and status = 'open'`;
  if (to === 'lost') await sql`update deals set status = 'lost', closed_at = now(), lost_reason = ${o.lostReason!} where business_id = ${id} and status = 'open'`;
  if (to === 'dnc') {
    // Someone who asked to be left alone should not keep a working link with their name on it in circulation.
    await sql`update concept_links set revoked_at = now() where revoked_at is null and concept_id in (select id from concepts where business_id = ${id})`;
    for (const [kind, value] of [['phone', b.phone_norm], ['email', b.email], ['domain', b.website_domain]] as const)
      if (value) await sql`insert into suppressions (org_id, kind, value, reason, created_by) values (${scope.orgId}, ${kind}, ${value}, ${`Do not contact: ${b.name}`}, ${scope.userId}) on conflict do nothing`;
    await sql`update follow_ups set done_at = now(), outcome = 'Cancelled: do not contact' where business_id = ${id} and done_at is null`;
    await sql`update message_drafts set status = 'discarded' where business_id = ${id} and status in ('draft', 'approved')`;
  }
  if (b.stage === 'dnc' && o.clearContacts) {
    // A detail that another do-not-contact lead shares stays on the list, because that business did not change its mind.
    for (const [kind, column, value] of [['phone', 'phone_norm', b.phone_norm], ['email', 'email', b.email], ['domain', 'website_domain', b.website_domain]] as const) {
      if (!value) continue;
      const gone = await sql`delete from suppressions where kind = ${kind} and value = ${value}
        and not exists (select 1 from businesses x where x.id <> ${id} and x.do_not_contact and x.merged_into is null and x.${sql(column)} = ${value}) returning id`;
      for (const s of gone) await audit(sql, scope, 'suppression.removed', 'suppression', s.id, { kind });
    }
  }
  await sql`insert into activities (org_id, business_id, type, meta, user_id, body) values (${scope.orgId}, ${id}, 'stage', ${sql.json({ from: b.stage, to })}, ${scope.userId}, ${o.lostReason ?? null})`;
  await audit(sql, scope, 'lead.stage', 'business', id, { from: b.stage, to, reason: o.lostReason });
}

export type BusinessPatch = Partial<Omit<BusinessInput, 'is_sample' | 'source_confidence'>> & { assigned_to?: string | null; website_status?: WebsiteStatus };

/** Applies only the fields present in the patch. A website status set here is recorded as a person's judgement. */
export async function updateBusiness(sql: Tx, scope: Scope, id: string, patch: BusinessPatch) {
  const [cur] = await sql`select name, category, country, website_url, website_checks from businesses where id = ${id} and merged_into is null for update`;
  if (!cur) throw notFound('Business');
  const c = normalizeInput({ ...patch, name: patch.name ?? cur.name, category: patch.category ?? cur.category, country: cur.country });
  if (patch.website_url && !c.website_url && !c.socials.length) throw badRequest('That does not look like a public web address.');
  if (patch.email && !c.email) throw badRequest('That email address is not valid.');
  if (patch.phone && !c.phone) throw badRequest('That phone number is not valid.');
  if (patch.whatsapp_url && !c.whatsapp_url) throw badRequest('Use a WhatsApp link that starts with https://wa.me/.');
  const set: Record<string, unknown> = {};
  const has = (k: keyof BusinessPatch) => patch[k] !== undefined;
  for (const k of ['trading_name', 'state', 'city', 'district', 'postcode', 'address', 'opening_hours', 'rating', 'review_count', 'category', 'whatsapp_url', 'email'] as const) if (has(k)) set[k] = c[k];
  if (has('industry')) set.industry = patch.industry || null;
  if (has('name')) Object.assign(set, { name: c.name, name_norm: c.name_norm });
  if (has('phone')) Object.assign(set, { phone: c.phone, phone_norm: c.phone_norm });
  if (has('socials') || (has('website_url') && c.socials.length)) set.socials = sql.json(json(c.socials));
  if (has('tags')) set.tags = c.tags;
  if (has('assigned_to')) {
    if (patch.assigned_to && !(await sql`select 1 from memberships where user_id = ${patch.assigned_to}`).length) throw badRequest('That person is not in your team.');
    set.assigned_to = patch.assigned_to ?? null;
  }
  const checks = [...(cur.website_checks as object[])];
  if (has('website_url')) {
    Object.assign(set, { website_url: c.website_url, website_domain: c.website_domain });
    if (c.website_url !== cur.website_url) Object.assign(set, { website_status: 'unknown', website_checked_at: null });
  }
  if (patch.website_status) {
    checks.push({ check: 'manual_search', result: patch.website_status === 'verified' ? 'found' : patch.website_status === 'not_found' ? 'not_found' : 'not_run', detail: 'Confirmed by a team member', at: new Date().toISOString() });
    Object.assign(set, { website_status: patch.website_status, website_checked_at: new Date(), website_checks: sql.json(json(checks.slice(-20))), verified_at: new Date() });
    if (patch.website_status === 'not_found') Object.assign(set, { website_url: null, website_domain: null });
  }
  if (Object.keys(set).length) {
    await sql`update businesses set ${sql(set as never)} where id = ${id}`;
    await audit(sql, scope, 'lead.updated', 'business', id, { fields: Object.keys(patch) });
  }
  if (patch.lat != null && patch.lng != null) await setLocation(sql, id, patch.lat, patch.lng);
  await rescore(sql, scope, id);
}
