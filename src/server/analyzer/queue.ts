import { audit } from '../audit';
import { updateBusiness } from '../businesses';
import { system, withOrg, type Scope, type Tx } from '../db';
import { badRequest, notFound } from '../errors';
import { enqueue } from '../queue';

export const analyzeKey = (businessId: string) => `analyze:${businessId}`;

export interface QueuedAnalysis {
  /** Null when the business has no address yet: the job looks for one first and creates the record when it finds it. */
  analysisId: string | null;
  jobId: string;
  /** False when the same analysis was already waiting or running. */
  created: boolean;
}

/** Creates the analysis record and its job. Asking twice while one is waiting returns the first one. */
export async function queueAnalysis(scope: Scope, businessId: string, o: { url?: string | null; priority?: number } = {}): Promise<QueuedAnalysis> {
  const asked = await withOrg(scope, async (sql) => {
    const [b] = await sql`select website_url from businesses where id = ${businessId} and merged_into is null`;
    if (!b) throw notFound('Business');
    let url = b.website_url as string | null;
    if (o.url && o.url !== url) {
      await updateBusiness(sql, scope, businessId, { website_url: o.url });
      const [now] = await sql`select website_url from businesses where id = ${businessId}`;
      url = now!.website_url;
      // A Facebook or Instagram address is stored as a profile, not as the website.
      if (!url) throw badRequest('That is a profile on another platform. Enter the address of the business’s own website.');
    }
    const [running] = await sql`select payload->>'analysisId' as id from jobs where dedupe_key = ${analyzeKey(businessId)} and status in ('queued', 'running')`;
    if (running) return { id: running.id as string | null, waiting: true };
    if (!url) return { id: null, waiting: false };
    const [a] = await sql`insert into site_analyses (org_id, business_id, url, created_by) values (${scope.orgId}, ${businessId}, ${url}, ${scope.userId}) returning id`;
    await audit(sql, scope, 'analysis.requested', 'business', businessId, { url });
    return { id: a!.id as string, waiting: false };
  });
  const analysisId = asked.id;
  const jobId = await enqueue('analyze_site', { businessId, ...(analysisId ? { analysisId } : {}) }, { orgId: scope.orgId, userId: scope.userId, dedupeKey: analyzeKey(businessId), priority: o.priority ?? 10, maxAttempts: 2 });
  // Two people can ask in the same moment. The job that got in first decides which record is real.
  const [job] = await system`select payload->>'analysisId' as id from jobs where id = ${jobId}`;
  const actual = (job?.id as string | null) ?? null;
  const lost = !!analysisId && !asked.waiting && actual !== analysisId;
  if (lost) await withOrg(scope, (sql) => sql`delete from site_analyses where id = ${analysisId} and status = 'queued'`);
  return { analysisId: actual, jobId, created: !asked.waiting && !lost };
}

/** Columns shared by every analysis list. `job` is the waiting or running job, for live progress. */
export const analysisColumns = (sql: Tx) => sql`
  a.id, a.business_id, a.url, a.final_url,
  -- A record whose job is gone will never finish, whatever its own status says.
  case when a.status in ('queued', 'running') and j.id is null and a.created_at < now() - interval '1 minute' then 'failed' else a.status end as status,
  a.site_status, a.scores, a.metrics->>'explanation' as explanation, a.error, a.created_at, a.finished_at,
  case when j.id is null then null else jsonb_build_object('id', j.id, 'status', j.status, 'progress', j.progress) end as job`;
export const analysisJob = (sql: Tx) => sql`left join lateral (select id, status, progress from jobs where org_id = a.org_id and status in ('queued', 'running') and payload->>'analysisId' = a.id::text limit 1) j on true`;

/** The job that looks for a website before there is an analysis record. */
export async function pendingJob(sql: Tx, businessId: string) {
  const [j] = await sql`select id, status, progress, payload->>'analysisId' as analysis_id from jobs where dedupe_key = ${analyzeKey(businessId)} and status in ('queued', 'running')`;
  return j ?? null;
}
