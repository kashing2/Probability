import { analysisColumns, analysisJob } from '@/server/analyzer/queue';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const [analysis] = await sql`select ${analysisColumns(sql)}, a.findings, a.metrics, a.detected from site_analyses a ${analysisJob(sql)} where a.id = ${params.id!}`;
    if (!analysis) throw notFound('Analysis');
    const [business] = await sql`select id, name, industry, city, district, state, website_url, website_status, digital_maturity, opportunity_score, score_confidence, stage, is_sample, do_not_contact from businesses where id = ${analysis.business_id}`;
    const files = await sql`select id, label, width, height, size from files where analysis_id = ${params.id!} order by created_at`;
    return { analysis, business, files };
  })
);
