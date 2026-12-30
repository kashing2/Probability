import { z } from 'zod';
import { SCORE_BANDS } from '@/lib/stages';
import { route } from '@/server/api';
import { listBusinesses } from '@/server/businesses';
import { withOrg } from '@/server/db';

const query = z.object({
  band: z.enum(SCORE_BANDS.map((b) => b.id) as [string, ...string[]]).optional(), industry: z.string().max(40).optional(), state: z.string().max(10).optional(),
  website_status: z.enum(['verified', 'not_found', 'unavailable', 'inaccessible', 'unknown']).optional(), min_confidence: z.coerce.number().int().min(0).max(100).optional(), limit: z.coerce.number().int().min(1).max(200).default(20)
});
export const GET = route({ permission: 'data.read', query }, ({ scope, query: q }) =>
  withOrg(scope, async (sql) => {
    const stage = ['discovered', 'qualified', 'review'];
    const k = SCORE_BANDS.findIndex((b) => b.id === q.band);
    const range = k < 0 ? {} : { min_score: SCORE_BANDS[k]!.min, max_score: k ? SCORE_BANDS[k - 1]!.min - 1 : 100 };
    const list = await listBusinesses(sql, scope, { stage, industry: q.industry ? [q.industry] : undefined, state: q.state ? [q.state] : undefined, website_status: q.website_status ? [q.website_status] : undefined, min_confidence: q.min_confidence, ...range, sort: 'score', limit: q.limit });
    const reasons = new Map((await sql`select id, score_breakdown from businesses where id = any(${list.items.map((b) => b.id)})`).map((r) => [r.id as string, r.score_breakdown]));
    const rows = await sql`select width_bucket(opportunity_score, ${[...SCORE_BANDS].reverse().map((b) => b.min)}::int[]) as b, count(*)::int as n from businesses
      where merged_into is null and stage = any(${stage}) and opportunity_score is not null and ${q.industry ? sql`industry = ${q.industry}` : sql`true`} and ${q.state ? sql`state = ${q.state}` : sql`true`}
        and ${q.website_status ? sql`website_status = ${q.website_status}` : sql`true`} and ${q.min_confidence ? sql`score_confidence >= ${q.min_confidence}` : sql`true`} group by 1`;
    const order = [...SCORE_BANDS].reverse();
    return { items: list.items.map((b) => ({ ...b, score_breakdown: reasons.get(b.id) ?? null })), total: list.total, bands: Object.fromEntries(rows.map((r) => [order[r.b - 1]!.id, r.n])) };
  })
);
