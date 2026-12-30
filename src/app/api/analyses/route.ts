import { z } from 'zod';
import { cleanUrl, isHostedProfile } from '@/lib/normalize';
import { analysisColumns, analysisJob, queueAnalysis } from '@/server/analyzer/queue';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { createBusiness } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { badRequest } from '@/server/errors';

const query = z.object({
  /** "active" is waiting or running. The website statuses filter finished analyses. */
  status: z.enum(['active', 'done', 'failed', 'verified', 'unavailable', 'inaccessible', 'unknown']).optional(),
  limit: z.coerce.number().int().min(1).max(100).default(30),
  offset: z.coerce.number().int().min(0).max(1_000_000).default(0)
});
export const GET = route({ permission: 'data.read', query }, ({ scope, query: q }) =>
  withOrg(scope, async (sql) => {
    const all = sql`select ${analysisColumns(sql)}, b.name as business_name, b.is_sample, (select f.id from files f where f.analysis_id = a.id and f.label = 'desktop' limit 1) as thumb
      from site_analyses a join businesses b on b.id = a.business_id and b.merged_into is null ${analysisJob(sql)}`;
    const where = !q.status ? sql`` : q.status === 'active' ? sql`where x.status in ('queued', 'running')` : q.status === 'done' || q.status === 'failed' ? sql`where x.status = ${q.status}` : sql`where x.status = 'done' and x.site_status = ${q.status}`;
    const items = await sql`select x.*, count(*) over ()::int as total from (${all}) x ${where} order by x.created_at desc limit ${q.limit} offset ${q.offset}`;
    return { items: items.map(({ total: _t, ...x }) => x), total: items[0]?.total ?? 0 };
  })
);

/** Quick test of any public address: finds or creates the business record, then queues the analysis. */
const body = z.object({ url: z.string().trim().min(3, 'Enter a web address.').max(500), name: z.string().trim().min(1, 'Enter the business name.').max(300) });
export const POST = route({ permission: 'leads.write', body, limit: 30 }, async ({ scope, body: b }) => {
  const url = cleanUrl(b.url);
  if (!url) throw badRequest('That does not look like a public web address. Try something like klinikabc.com.my.');
  if (isHostedProfile(url)) throw badRequest('That is a page on another platform. Enter the address of the business’s own website.');
  const made = await withOrg(scope, async (sql) => {
    const r = await createBusiness(sql, scope, { name: b.name, website_url: url }, { provider: 'manual', source_url: url, attribution: 'Entered by your team' });
    await audit(sql, scope, r.status === 'created' ? 'lead.created' : 'lead.matched', 'business', r.id, { source: 'analysis' });
    return r;
  });
  return { businessId: made.id, matched: made.status === 'matched', ...(await queueAnalysis(scope, made.id)) };
});
