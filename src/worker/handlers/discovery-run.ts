import type { DailyReport, ScheduleConfig } from '@/lib/automation';
import { place } from '@/lib/format';
import type { ScoreBreakdown } from '@/lib/intel';
import { recommendations } from '@/server/crm/follow-ups';
import { system, withOrg, json } from '@/server/db';
import { discover, saveListings } from '@/server/discovery';
import { scheduleConfig } from '@/server/automation';
import { Cancelled, PermanentError, requireScope, type JobHandler } from '../types';
import { analyzeSiteJob } from './analyze-site';

const PAGE = 50;
/** How far down the results one run looks for businesses that are not saved yet. */
const MAX_PAGES = 40;

/** Finds new businesses, checks their websites, and writes the internal report. It never contacts anyone. */
export const discoveryRun: JobHandler = async (ctx) => {
  const scope = requireScope(ctx);
  const scheduleId = String(ctx.payload.scheduleId ?? '');
  const [s] = await withOrg(scope, (sql) => sql`select id, name, config from schedules where id = ${scheduleId}`);
  if (!s) throw new PermanentError('The schedule was deleted.');
  const parsed = scheduleConfig.safeParse(s.config);
  if (!parsed.success) throw new PermanentError('The schedule’s settings are not valid. Open it in Automation and save it again.');
  const c = parsed.data as ScheduleConfig;
  const notes: string[] = [];
  const total = 3 + c.maxAnalyses;

  // A retry continues with what the first attempt saved, so the quota holds for the run as a whole.
  let run = ctx.payload.run as { ids: string[]; examined: number; found: number | null; matched: number; duplicates: number } | undefined;
  if (!run) {
    await ctx.progress('Searching for businesses', 0, total);
    const fresh: string[] = [];
    let examined = 0, found: number | null = null;
    for (let page = 0; page < MAX_PAGES && fresh.length < c.maxNew; page++) {
      const r = await discover(scope, c.provider, c.criteria, { limit: PAGE, offset: page * PAGE });
      found = r.total ?? found;
      examined += r.items.length;
      for (const x of r.items) if (!x.saved_as && fresh.length < c.maxNew) fresh.push(x.id);
      if (r.items.length < PAGE) break;
      await ctx.progress('Searching for businesses', 0, total);
    }
    if (!fresh.length) notes.push(examined ? 'Every matching business is already in your database. Widen the search to find more.' : 'The search matched nothing.');
    await ctx.progress(`Saving ${fresh.length} businesses`, 1, total);
    const saved = fresh.length ? await saveListings(scope, c.provider, fresh, { via: 'schedule' }) : { items: [], matched: 0, skipped: [] };
    if (saved.skipped.length) notes.push(`${saved.skipped.length} results could not be stored under the source’s terms.`);
    run = { ids: saved.items.filter((x) => x.status === 'created').map((x) => x.id), examined, found, matched: saved.matched, duplicates: saved.items.filter((x) => x.duplicates).length };
    await system`update jobs set payload = payload || ${system.json(json({ run }))} where id = ${ctx.id}`;
  }

  const queue = await withOrg(scope, (sql) => sql`select id, name from businesses where id = any(${run.ids}) and merged_into is null and not do_not_contact and website_checked_at is null order by opportunity_score desc nulls last limit ${c.maxAnalyses}`);
  let analysed = 0, failed = 0, unreached = 0;
  for (const [k, b] of queue.entries()) {
    const label = `Checking ${b.name}`;
    await ctx.progress(label, 2 + k, total);
    try {
      const r = (await analyzeSiteJob({ ...ctx, payload: { businessId: b.id }, progress: (m) => ctx.progress(`${label}: ${m}`, 2 + k, total) })) as { analysisId: string | null; status?: string };
      if (r.analysisId && r.status === 'unknown') unreached++;
      else analysed++;
    } catch (e) {
      if (e instanceof Cancelled) throw e;
      failed++;
    }
  }
  if (failed) notes.push(`${failed} website checks failed. They can be started again from the lead.`);
  if (unreached) notes.push(`${unreached} website${unreached === 1 ? '' : 's'} could not be visited from this server, so nothing is known about ${unreached === 1 ? 'it' : 'them'} yet.`);
  if (run.ids.length > c.maxAnalyses && c.maxAnalyses) notes.push(`${run.ids.length - c.maxAnalyses} new leads were not checked because of this schedule’s limit of ${c.maxAnalyses} website checks.`);

  await ctx.progress('Writing the report', total - 1, total);
  return withOrg(scope, async (sql) => {
    const top = await sql`select id, name, city, district, state, opportunity_score as score, score_confidence as confidence, score_breakdown, website_url,
        exists (select 1 from site_analyses a where a.business_id = businesses.id and a.status = 'done' and a.site_status <> 'unknown') as tested from businesses
      where id = any(${run.ids}) and merged_into is null and opportunity_score is not null order by opportunity_score desc, score_confidence desc limit ${c.shortlist}`;
    const [m] = await sql`select count(*)::int as n from businesses where id = any(${run.ids}) and website_status = 'not_found'`;
    const [f] = await sql`select count(*)::int as n from follow_ups where done_at is null and due_at < now() + interval '1 day'`;
    const recs = await recommendations(sql, scope, { limit: 8 });
    const report: DailyReport = {
      found: run.found, examined: run.examined, created: run.ids.length, matched: run.matched, possible_duplicates: run.duplicates, analysed, not_analysed: failed, unreached, websites_confirmed_missing: m!.n,
      shortlist: top.map((b) => ({ id: b.id, name: b.name, place: place(b as never), score: b.score, confidence: b.confidence, checked: b.tested, reason: b.website_url && !b.tested ? 'Has a website that has not been tested yet.' : topReason(b.score_breakdown as ScoreBreakdown | null) })),
      follow_ups_due: f!.n, recommendations: recs.map((r) => ({ business_id: r.business_id, business_name: r.business_name, reason: r.reason, action: r.action })), notes
    };
    const [org] = await sql`select timezone from organizations where id = ${scope.orgId}`;
    const [row] = await sql`insert into daily_reports (org_id, schedule_id, day, content) values (${scope.orgId}, ${scheduleId}, (now() at time zone ${org!.timezone})::date, ${sql.json(json(report))}) returning id`;
    return { reportId: row!.id, created: run.ids.length, analysed };
  });
};

const topReason = (b: ScoreBreakdown | null) => (b?.factors ?? []).filter((f) => f.applicable && f.value && !['geo', 'freshness', 'fit', 'contact', 'active'].includes(f.id)).sort((x, y) => y.points - x.points).slice(0, 2).map((f) => f.reason).join(' ') || 'No clear need on record yet.';
