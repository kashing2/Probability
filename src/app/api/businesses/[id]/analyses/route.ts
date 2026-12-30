import { z } from 'zod';
import { analysisColumns, analysisJob, pendingJob, queueAnalysis } from '@/server/analyzer/queue';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';

/** History of one business, newest first, with its pictures. `pending` is a job that is still looking for a website. */
export const GET = route({ permission: 'data.read' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const items = await sql`select ${analysisColumns(sql)},
        coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'label', f.label, 'width', f.width, 'height', f.height) order by f.created_at) from files f where f.analysis_id = a.id), '[]') as files
      from site_analyses a ${analysisJob(sql)} where a.business_id = ${params.id!} order by a.created_at desc limit 50`;
    const [business] = await sql`select name, website_url, website_status, website_checks, website_checked_at from businesses where id = ${params.id!}`;
    if (!business) throw notFound('Business');
    return { business, items, pending: await pendingJob(sql, params.id!) };
  })
);

const body = z.object({ url: z.string().trim().min(3).max(500).optional() });
export const POST = route({ permission: 'leads.write', body, limit: 30 }, ({ scope, params, body: b }) => queueAnalysis(scope, params.id!, { url: b.url }));
