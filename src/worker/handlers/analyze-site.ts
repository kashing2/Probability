import type { WebsiteCheck } from '@/lib/intel';
import { domainOf, parsePhone } from '@/lib/normalize';
import { industryById } from '@/lib/taxonomy';
import { analyzeSite, type AnalyzeOptions } from '@/server/analyzer';
import { findWebsite } from '@/server/analyzer/find-website';
import { searchProviders } from '@/server/analyzer/web-search';
import type { SiteReport } from '@/server/analyzer/types';
import { addSource, isSuppressed, rescore, setStage } from '@/server/businesses';
import { json, withOrg, type Scope, type Tx } from '@/server/db';
import { saveFile, storage } from '@/server/storage';
import { Cancelled, PermanentError, requireScope, type JobContext, type JobHandler } from '../types';

const KEEP_CHECKS = 20;
const note = (sql: Tx, scope: Scope, businessId: string, body: string, meta: object) =>
  sql`insert into activities (org_id, business_id, type, body, meta, user_id) values (${scope.orgId}, ${businessId}, 'system', ${body}, ${sql.json(json(meta))}, ${scope.userId})`;

/** Tests a business's website and updates its record. Without an address it first tries to find one. */
export const analyzeSiteJob: JobHandler = (ctx) => run(ctx);

/** `options` is only passed by tests, to reach local fixture sites. */
export async function run(ctx: JobContext, options: AnalyzeOptions = {}): Promise<object> {
  const scope = requireScope(ctx);
  const businessId = String(ctx.payload.businessId ?? '');
  let analysisId = ctx.payload.analysisId ? String(ctx.payload.analysisId) : null;
  const load = () =>
    withOrg(scope, async (sql) => {
      const [b] = await sql`select id, name, trading_name, industry, country, city, postcode, email, phone, website_url from businesses where id = ${businessId} and merged_into is null`;
      if (!b) throw new PermanentError('The business was deleted or merged before its website was tested.');
      return b;
    });
  let b = await load();
  let url: string | null = null;
  if (analysisId) {
    const [a] = await withOrg(scope, (sql) => sql`update site_analyses set status = 'running', error = null where id = ${analysisId} returning url`);
    if (!a) throw new PermanentError('The analysis was deleted before it started.');
    url = a.url;
  }

  try {
    url ??= b.website_url;
    if (!url) {
      await ctx.progress('Looking for a website');
      const found = await findWebsite(b as never, { providers: searchProviders(scope), onProgress: (m) => ctx.progress(m) });
      await withOrg(scope, async (sql) => {
        const [cur] = await sql`select website_url from businesses where id = ${businessId} for update`;
        if (cur?.website_url) return; // Someone entered an address meanwhile. That one is tested next.
        await sql`update businesses set website_checks = ${sql.json(json(await mergeChecks(sql, businessId, found.checks)))}, website_checked_at = now(),
          website_url = ${found.url}, website_domain = ${domainOf(found.url)}, website_status = case when ${found.status} = 'not_found' then 'not_found' else website_status end where id = ${businessId}`;
        if (!found.url) {
          const tried = found.checks.filter((c) => c.result !== 'not_run').length;
          await note(sql, scope, businessId, found.status === 'not_found' ? 'A search found no website.' : `${tried ? `No website of this business at ${tried} likely address${tried === 1 ? '' : 'es'}.` : 'The name gives no address to try.'} The website status stays unknown until a full search is done.`, { kind: 'website_search', status: found.status });
          await rescore(sql, scope, businessId);
        }
      });
      b = await load();
      url = b.website_url;
      if (!url) return { analysisId: null, website: found.status };
    }
    if (!analysisId) {
      const [a] = await withOrg(scope, (sql) => sql`insert into site_analyses (org_id, business_id, url, status, created_by) values (${scope.orgId}, ${businessId}, ${url!}, 'running', ${scope.userId}) returning id`);
      analysisId = a!.id as string;
    }
    const trade = b.industry ? industryById.get(b.industry) : undefined;
    const r = await analyzeSite(url, { ...options, country: b.country, expects: { booking: !!trade?.booking, store: !!trade?.retail }, onProgress: (m, d, t) => ctx.progress(m, d, t) });
    await withOrg(scope, (sql) => store(sql, scope, businessId, analysisId!, url!, b.country, r));
    return { analysisId, status: r.status, overall: r.scores.overall };
  } catch (e) {
    if (analysisId) {
      const message = e instanceof Cancelled ? 'Cancelled.' : e instanceof Error ? e.message.split('\n')[0]!.slice(0, 500) : String(e);
      await withOrg(scope, (sql) => sql`update site_analyses set status = 'failed', error = ${message}, finished_at = now() where id = ${analysisId}`).catch(() => {});
    }
    throw e;
  }
}

async function mergeChecks(sql: Tx, businessId: string, add: WebsiteCheck[]) {
  const [b] = await sql`select website_checks from businesses where id = ${businessId}`;
  return [...((b?.website_checks as WebsiteCheck[]) ?? []), ...add].slice(-KEEP_CHECKS);
}

async function store(sql: Tx, scope: Scope, businessId: string, analysisId: string, url: string, country: string, r: SiteReport) {
  const [b] = await sql`select website_url, website_status, phone, email, whatsapp_url, stage from businesses where id = ${businessId} for update`;
  if (!b) throw new PermanentError('The business was deleted while its website was tested.');
  // A retry after a crash must not leave two sets of pictures.
  for (const f of await sql`delete from files where analysis_id = ${analysisId} returning storage_key`) await storage.delete(f.storage_key);
  for (const s of r.shots) await saveFile(sql, scope, { kind: 'screenshot', name: `${domainOf(url) ?? 'website'}-${s.label}.jpg`, mime: 'image/jpeg', data: s.data, label: s.label, width: s.width, height: s.height, businessId, analysisId });
  await sql`update site_analyses set status = 'done', site_status = ${r.status}, final_url = ${r.finalUrl}, scores = ${sql.json(json(r.scores))}, findings = ${sql.json(json(r.findings))},
    metrics = ${sql.json(json({ ...r.metrics, explanation: r.explanation, page_title: r.title }))}, detected = ${sql.json(json(r.detected))}, error = null, finished_at = now() where id = ${analysisId}`;

  // The address was changed while the old one was being tested: keep the report, leave the business alone.
  if (b.website_url === url) {
    const check: WebsiteCheck = { check: 'page_load', result: r.status === 'verified' ? 'found' : 'error', detail: r.explanation, at: new Date().toISOString() };
    const ok = r.status === 'verified';
    // "unknown" means we learned nothing, for example because our own network blocked the visit. It never replaces an earlier result.
    const status = r.status === 'unknown' ? b.website_status : r.status;
    await sql`update businesses set website_status = ${status}, website_checks = ${sql.json(json(await mergeChecks(sql, businessId, [check])))}, website_checked_at = now(),
      verified_at = case when ${ok} then now() else verified_at end, digital_maturity = case when ${r.status === 'unknown'} then digital_maturity else ${r.maturity}::int end where id = ${businessId}`;
    if (ok) await fillContacts(sql, scope, businessId, country, b, r);
  }
  await note(sql, scope, businessId, r.status === 'verified' ? `Website analysed. Overall score ${r.scores.overall ?? 'not available'}${r.scores.overall === null ? '' : ' of 100'}.` : `Website checked. ${r.explanation}`, { kind: 'analysis', analysisId, status: r.status, overall: r.scores.overall });
  await rescore(sql, scope, businessId);
}

/** Adds contacts the official website publishes where the record has none. Existing values are never replaced. */
async function fillContacts(sql: Tx, scope: Scope, id: string, country: string, b: Record<string, unknown>, r: SiteReport) {
  const phone = b.phone ? null : parsePhone(r.detected.phones[0], country);
  const add = {
    ...(phone ? { phone: phone.display, phone_norm: phone.e164 } : {}),
    ...(!b.email && r.detected.emails[0] ? { email: r.detected.emails[0] } : {}),
    ...(!b.whatsapp_url && r.detected.whatsapp[0] ? { whatsapp_url: r.detected.whatsapp[0] } : {})
  };
  if (Object.keys(add).length) await sql`update businesses set ${sql(add as never)} where id = ${id}`;
  const seen = { phones: r.detected.phones, emails: r.detected.emails, whatsapp: r.detected.whatsapp, socials: r.detected.socials };
  if (Object.values(seen).some((x) => x.length)) await addSource(sql, scope, id, { provider: 'website', external_id: id, source_url: r.finalUrl, attribution: 'Published on the business’s own website', fields: { ...seen, filled: Object.keys(add).filter((k) => k !== 'phone_norm') } });
  // A new detail can reveal that this company asked not to be contacted.
  const stop = await isSuppressed(sql, { phone_norm: phone?.e164 ?? null, email: (add.email as string) ?? null, website_domain: domainOf(r.finalUrl) });
  if (stop && b.stage !== 'dnc') await setStage(sql, scope, id, 'dnc');
}
