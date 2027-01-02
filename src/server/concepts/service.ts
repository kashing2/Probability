import { buildContent } from '@/lib/concepts/build';
import { directionById, suggestedDirection } from '@/lib/concepts/directions';
import { findClaims, type ClaimHit } from '@/lib/concepts/guard';
import { conceptContent, type ConceptContent, type ConceptFacts, type DirectionId, type Lang } from '@/lib/concepts/schema';
import { stateName } from '@/lib/format';
import type { Business } from '@/lib/types';
import { audit } from '../audit';
import { getBusiness, orgSettings } from '../businesses';
import { json, withOrg, type Scope, type Tx } from '../db';
import { env } from '../env';
import { badRequest, notFound } from '../errors';
import { enqueue } from '../queue';
import { storage } from '../storage';
import { refineCopy } from './ai';
import { conceptPage } from './page';

export interface ConceptRow {
  id: string;
  business_id: string;
  title: string;
  direction: DirectionId;
  language: Lang;
  content: ConceptContent;
  engine: string;
  created_at: string;
  updated_at: string;
}
export interface ConceptFile { id: string; label: string; name: string; width: number | null; height: number | null; created_at: string }

/** Only fields a person can check against the record. Everything else on the page is generic trade wording or a marked placeholder. */
export const conceptFacts = (b: Business): ConceptFacts => ({
  id: b.id, name: b.trading_name || b.name, city: b.city ?? b.district, state: stateName(b.state), address: b.address, phone: b.phone, email: b.email,
  hours: b.opening_hours ?? null, whatsapp: b.whatsapp_url, industry: b.industry, isSample: b.is_sample
});
export async function orgName(sql: Tx, scope: Scope): Promise<string> {
  const [o] = await sql`select name from organizations where id = ${scope.orgId}`;
  return o!.name;
}
const titleFor = (facts: ConceptFacts, d: DirectionId) => `${facts.name.slice(0, 120)}, ${directionById[d].label}`;

async function insert(sql: Tx, scope: Scope, c: Pick<ConceptRow, 'business_id' | 'title' | 'direction' | 'language' | 'content' | 'engine'>) {
  const [r] = await sql`insert into concepts (org_id, business_id, title, direction, language, content, engine, created_by)
    values (${scope.orgId}, ${c.business_id}, ${c.title}, ${c.direction}, ${c.language}, ${sql.json(json(c.content))}, ${c.engine}, ${scope.userId}) returning id`;
  return r!.id as string;
}

export async function createConcept(scope: Scope, i: { businessId: string; direction?: DirectionId; language: Lang }) {
  const business = await withOrg(scope, (sql) => getBusiness(sql, i.businessId));
  const facts = conceptFacts(business);
  const direction = i.direction ?? suggestedDirection(facts.industry);
  const base = buildContent(facts, i.language, direction);
  const { ai } = await withOrg(scope, (sql) => orgSettings(sql, scope));
  const { content, engine, note } = ai.conceptCopy ? await refineCopy(scope, base, facts, i.language) : { content: base, engine: 'rules', note: undefined };
  const id = await withOrg(scope, async (sql) => {
    const id = await insert(sql, scope, { business_id: business.id, title: titleFor(facts, direction), direction, language: i.language, content, engine });
    await sql`insert into activities (org_id, business_id, type, body, meta, user_id) values (${scope.orgId}, ${business.id}, 'system', ${`Website concept created in the ${directionById[direction].label} direction.`}, ${sql.json({ kind: 'concept', conceptId: id })}, ${scope.userId})`;
    await audit(sql, scope, 'concept.created', 'concept', id, { business: business.id, direction, language: i.language, engine });
    return id;
  });
  return { id, engine, note };
}

export async function getConcept(sql: Tx, id: string): Promise<ConceptRow> {
  const [c] = await sql`select id, business_id, title, direction, language, content, engine, created_at, updated_at from concepts where id = ${id}`;
  if (!c) throw notFound('Concept');
  return c as unknown as ConceptRow;
}

export async function listConcepts(sql: Tx, o: { business?: string; q?: string; limit: number; offset: number }) {
  const where = sql`${o.business ? sql`c.business_id = ${o.business}` : sql`true`} and ${o.q ? sql`(c.title ilike ${`%${o.q.replace(/[%_\\]/g, '\\$&')}%`} or b.name ilike ${`%${o.q.replace(/[%_\\]/g, '\\$&')}%`})` : sql`true`}`;
  const items = await sql`
    select c.id, c.business_id, c.title, c.direction, c.language, c.engine, c.created_at, c.updated_at, b.name as business_name, b.city, b.state, b.industry, b.is_sample,
      (select count(*)::int from concept_links l where l.concept_id = c.id and l.revoked_at is null and l.expires_at > now()) as active_links,
      (select coalesce(sum(l.views), 0)::int from concept_links l where l.concept_id = c.id) as views
    from concepts c join businesses b on b.id = c.business_id where ${where} order by c.updated_at desc limit ${o.limit} offset ${o.offset}`;
  const [n] = await sql`select count(*)::int as total from concepts c join businesses b on b.id = c.business_id where ${where}`;
  return { items, total: n!.total as number };
}

/** Newest finished test of the existing website, with the pictures the comparison needs. */
export async function currentSite(sql: Tx, businessId: string) {
  const [a] = await sql`select id, url, site_status, finished_at from site_analyses where business_id = ${businessId} and status = 'done' and site_status = 'verified' order by created_at desc limit 1`;
  if (!a) return null;
  const files = await sql`select id, label, width, height, storage_key from files where analysis_id = ${a.id} order by created_at`;
  return { id: a.id as string, url: a.url as string, finished_at: a.finished_at as string, files: files as unknown as (ConceptFile & { storage_key: string })[] };
}

/** The copy starts from trade wording, so "edited" tells the interface whether a language change would discard somebody's work. */
export const isEdited = (c: ConceptRow, facts: ConceptFacts) => {
  const start = buildContent(facts, c.language, c.direction);
  return JSON.stringify(ordered({ ...c.content, palette: '', order: [] })) !== JSON.stringify(ordered({ ...start, palette: '', order: [] }));
};
/** jsonb does not keep key order. */
const ordered = (v: unknown): unknown =>
  Array.isArray(v) ? v.map(ordered) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, x]) => [k, ordered(x)])) : v;

export async function conceptDetail(sql: Tx, id: string) {
  const c = await getConcept(sql, id);
  const b = await getBusiness(sql, c.business_id);
  const facts = conceptFacts(b);
  const [files, jobs, site, sent] = [
    await sql`select id, label, name, width, height, created_at from files where concept_id = ${id} order by created_at desc`,
    await sql`select distinct on (kind) id, kind, status, progress, error, created_at from jobs where kind in ('concept_screenshots', 'concept_export') and payload->>'conceptId' = ${id} order by kind, created_at desc`,
    await currentSite(sql, c.business_id),
    await sql`select at, meta->>'reference' as reference from activities where business_id = ${c.business_id} and meta->>'kind' = 'factory_sent' and meta->>'conceptId' = ${id} order by at desc limit 1`
  ];
  return {
    concept: c, facts, edited: isEdited(c, facts), claims: findClaims(c.content) as ClaimHit[], files: files as unknown as ConceptFile[], jobs,
    business: { id: b.id, name: b.name, industry: b.industry, is_sample: b.is_sample, do_not_contact: b.do_not_contact, website_url: b.website_url, website_status: b.website_status, website_checked_at: b.website_checked_at },
    site: site && { ...site, files: site.files.map(({ storage_key: _k, ...f }) => f) },
    factory: { configured: !!(env.factoryUrl && env.factorySecret), sent: sent[0] ?? null }
  };
}

export interface ConceptPatch { title?: string; direction?: DirectionId; language?: Lang; content?: unknown }

/** The palette keeps its position when the direction changes, so four businesses next to each other stay different. */
function movePalette(c: ConceptContent, from: DirectionId, to: DirectionId): ConceptContent {
  const k = directionById[from].palettes.findIndex((p) => p.id === c.palette);
  return { ...c, palette: directionById[to].palettes[Math.max(0, k)]!.id };
}
/** Text in another language starts again from the trade wording, because nothing here translates what a person wrote. */
export function inLanguage(c: Pick<ConceptRow, 'content' | 'direction'>, facts: ConceptFacts, lang: Lang): ConceptContent {
  return { ...buildContent(facts, lang, c.direction), palette: c.content.palette, order: c.content.order };
}

export async function updateConcept(sql: Tx, scope: Scope, id: string, p: ConceptPatch): Promise<ConceptRow> {
  const [locked] = await sql`select id from concepts where id = ${id} for update`;
  if (!locked) throw notFound('Concept');
  const c = await getConcept(sql, id);
  let { content, engine } = c;
  const next = { title: p.title ?? c.title, direction: p.direction ?? c.direction, language: p.language ?? c.language };
  if (p.content !== undefined) {
    const r = conceptContent.safeParse(p.content);
    if (!r.success) throw badRequest(r.error.issues[0]!.message, r.error.issues.map((x) => ({ path: x.path.join('.'), message: x.message })));
    content = r.data;
  }
  if (next.language !== c.language && p.content === undefined) {
    content = inLanguage(c, conceptFacts(await getBusiness(sql, c.business_id)), next.language);
    engine = 'rules';
  }
  if (next.direction !== c.direction) {
    if (p.content === undefined) content = movePalette(content, c.direction, next.direction);
    // A title nobody changed names the direction, so it follows along.
    if (p.title === undefined && c.title.endsWith(`, ${directionById[c.direction].label}`)) next.title = c.title.slice(0, -directionById[c.direction].label.length) + directionById[next.direction].label;
  }
  await sql`update concepts set title = ${next.title}, direction = ${next.direction}, language = ${next.language}, engine = ${engine}, content = ${sql.json(json(content))} where id = ${id}`;
  // Every keystroke is saved, so only changes of direction, language or name are worth a line in the audit log.
  const meta = Object.fromEntries((['title', 'direction', 'language'] as const).filter((k) => next[k] !== c[k]).map((k) => [k, next[k]]));
  if (Object.keys(meta).length) await audit(sql, scope, 'concept.updated', 'concept', id, meta);
  return getConcept(sql, id);
}

export async function duplicateConcept(sql: Tx, scope: Scope, id: string, o: { direction?: DirectionId; language?: Lang }) {
  const c = await getConcept(sql, id);
  const facts = conceptFacts(await getBusiness(sql, c.business_id));
  const direction = o.direction ?? c.direction, language = o.language ?? c.language;
  let content = language === c.language ? c.content : inLanguage(c, facts, language);
  if (direction !== c.direction) content = movePalette(content, c.direction, direction);
  const copy = await insert(sql, scope, { business_id: c.business_id, title: direction === c.direction ? `${c.title.slice(0, 150)}, copy` : titleFor(facts, direction), direction, language, content, engine: language === c.language ? c.engine : 'rules' });
  await audit(sql, scope, 'concept.duplicated', 'concept', copy, { from: id, direction, language });
  return { id: copy };
}

export async function deleteConcept(scope: Scope, id: string) {
  const keys = await withOrg(scope, async (sql) => {
    const c = await getConcept(sql, id);
    const files = await sql`select storage_key from files where concept_id = ${id}`;
    await sql`delete from concepts where id = ${id}`;
    await audit(sql, scope, 'concept.deleted', 'concept', id, { title: c.title, business: c.business_id });
    return files.map((f) => f.storage_key as string);
  });
  for (const k of keys) await storage.delete(k).catch(() => {});
}

/** Everything needed to draw one concept, read together so the page matches the record at that moment. */
export async function loadPage(scope: Scope, id: string, mode: 'preview' | 'public' | 'export') {
  const i = await withOrg(scope, async (sql) => {
    const c = await getConcept(sql, id);
    return { c, facts: conceptFacts(await getBusiness(sql, c.business_id)), org: await orgName(sql, scope) };
  });
  // Content written by an older version is checked again before it is drawn.
  const content = conceptContent.parse(i.c.content);
  return { ...i, html: await conceptPage({ content, direction: i.c.direction, language: i.c.language, org: i.org, facts: i.facts, mode }) };
}
/** A look at a direction before anything is saved. */
export async function trialPage(scope: Scope, businessId: string, direction: DirectionId, language: Lang) {
  const { facts, org } = await withOrg(scope, async (sql) => ({ facts: conceptFacts(await getBusiness(sql, businessId)), org: await orgName(sql, scope) }));
  return conceptPage({ content: buildContent(facts, language, direction), direction, language, org, facts, mode: 'preview' });
}

export async function queueConceptJob(scope: Scope, id: string, kind: 'concept_screenshots' | 'concept_export') {
  await withOrg(scope, (sql) => getConcept(sql, id));
  return { jobId: await enqueue(kind, { conceptId: id }, { orgId: scope.orgId, userId: scope.userId, dedupeKey: `${kind}:${id}`, priority: 5, maxAttempts: 2 }) };
}
