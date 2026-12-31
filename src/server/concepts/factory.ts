import { createHmac } from 'node:crypto';
import { rulesReport } from '@/lib/analyst';
import { directionById, paletteOf } from '@/lib/concepts/directions';
import type { ConceptContent } from '@/lib/concepts/schema';
import { texts } from '@/lib/concepts/guard';
import { audit } from '../audit';
import { withOrg, type Scope, type Tx } from '../db';
import { env } from '../env';
import { AppError } from '../errors';
import { dossier } from '../intel/evidence';
import { conceptFacts, getConcept, orgName, type ConceptRow } from './service';

export const BRIEF_VERSION = 1;

/** What we would propose to build, with catalogue prices. The same figures appear in the presentation and in the build brief. */
export async function proposal(sql: Tx, scope: Scope, businessId: string) {
  const d = await dossier(sql, scope, businessId);
  const report = rulesReport({ business: d.business, evidence: d.evidence, scores: d.analysis?.scores ?? null, settings: d.settings, portfolio: d.portfolio });
  return { dossier: d, solutions: report.solutions, scopeText: report.scope };
}

const placeholders = (c: ConceptContent) => texts(c).flatMap(({ path, text }) => [...text.matchAll(/\[\[([\s\S]*?)\]\]/g)].map((m) => ({ field: path, note: m[1]!.trim() })));

/** A versioned description of the concept that a build pipeline, or a person, can start work from. */
export async function buildBrief(sql: Tx, scope: Scope, conceptId: string) {
  const c: ConceptRow = await getConcept(sql, conceptId);
  const { dossier: d, solutions, scopeText } = await proposal(sql, scope, c.business_id);
  const b = d.business;
  const facts = conceptFacts(b);
  const dir = directionById[c.direction];
  const missing = (['address', 'phone', 'hours'] as const).filter((k) => !facts[k]).map((k) => ({ field: `business.${k}`, note: 'Not in the record.' }));
  return {
    kind: 'kode-scout.build-brief',
    version: BRIEF_VERSION,
    concept_id: c.id,
    generated_at: new Date().toISOString(),
    prepared_by: await orgName(sql, scope),
    business: {
      id: b.id, name: b.name, trading_name: b.trading_name, industry: b.industry, address: b.address, city: b.city, postcode: b.postcode, state: facts.state, country: b.country,
      phone: b.phone, email: b.email, whatsapp: b.whatsapp_url, hours: facts.hours, socials: b.socials, website: { url: b.website_url, status: b.website_status }, is_sample: b.is_sample,
      sources: d.sources
    },
    site: {
      language: c.language, content: c.content, copy_engine: c.engine,
      direction: { id: dir.id, name: dir.label, summary: dir.summary, palette: paletteOf(c.direction, c.content.palette), display_font: dir.display, body_font: dir.body, fonts: dir.faces.map((f) => ({ family: f.family, file: `${f.file}.woff2`, weight: f.weight, licence: 'OFL-1.1' })) }
    },
    observations: d.evidence.filter((e) => e.finding).map((e) => ({ finding: e.finding, statement: e.statement, ok: e.ok ?? null, source: e.source, observed_at: e.at })),
    scope: {
      summary: scopeText, currency: 'MYR', basis: 'Catalogue price range. An estimate, not a quotation.',
      items: solutions.map((s) => ({ id: s.itemId, service: s.service, name: s.name, low: s.low, high: s.high, weeks: s.weeks }))
    },
    /** Nobody has asked the owner yet. These must be settled before anything goes live. */
    to_confirm: [...placeholders(c.content), ...missing, { field: 'site.content', note: 'All copy and the list of services are suggestions for the owner to review.' }]
  };
}
export type BuildBrief = Awaited<ReturnType<typeof buildBrief>>;

/** `t` and the exact body are signed, so a captured request can be neither altered nor replayed later. */
export const signature = (secret: string, timestamp: string, body: string) => `sha256=${createHmac('sha256', secret).update(`${timestamp}.${body}`).digest('hex')}`;

/** Hands the brief to KODE FACTORY. The address comes from the installation's own configuration, never from a user or a record. */
export async function sendToFactory(scope: Scope, conceptId: string) {
  const url = env.factoryUrl, secret = env.factorySecret;
  if (!url || !secret) throw new AppError(409, 'KODE FACTORY is not configured. Download the build brief instead.');
  const brief = await withOrg(scope, (sql) => buildBrief(sql, scope, conceptId));
  if (brief.business.is_sample) throw new AppError(409, 'This is sample data, so it is not sent to KODE FACTORY.');
  const body = JSON.stringify(brief);
  const at = Math.floor(Date.now() / 1000).toString();
  let res: Response;
  try {
    res = await fetch(url, {
      method: 'POST', body, redirect: 'error', signal: AbortSignal.timeout(15_000),
      headers: { 'content-type': 'application/json', 'x-kode-timestamp': at, 'x-kode-signature': signature(secret, at, body), 'x-kode-event': 'build-brief.v1' }
    });
  } catch {
    throw new AppError(502, 'KODE FACTORY could not be reached. Nothing was recorded as sent.');
  }
  if (!res.ok) throw new AppError(502, `KODE FACTORY answered ${res.status}. Nothing was recorded as sent.`);
  const answer = (await res.json().catch(() => null)) as { id?: unknown; reference?: unknown } | null;
  const reference = [answer?.reference, answer?.id].find((x) => typeof x === 'string' || typeof x === 'number');
  await withOrg(scope, async (sql) => {
    await sql`insert into activities (org_id, business_id, type, body, meta, user_id) values (${scope.orgId}, ${brief.business.id}, 'system', 'Build brief sent to KODE FACTORY.', ${sql.json({ kind: 'factory_sent', conceptId, reference: reference === undefined ? null : String(reference).slice(0, 200) })}, ${scope.userId})`;
    await audit(sql, scope, 'concept.sent_to_factory', 'concept', conceptId, { reference: reference === undefined ? null : String(reference).slice(0, 200) });
  });
  return { sent: true, reference: reference === undefined ? null : String(reference) };
}
