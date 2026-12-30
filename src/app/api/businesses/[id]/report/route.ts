import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { analyse } from '@/server/intel/analyst';

export const maxDuration = 120;
export const GET = route({ permission: 'data.read' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => ({ report: (await sql`select id, engine, model, content, evidence, created_at from analyst_reports where business_id = ${params.id!} order by created_at desc limit 1`)[0] ?? null }))
);
export const POST = route({ permission: 'leads.write', limit: 20 }, async ({ scope, params }) => ({ report: await analyse(scope, params.id!) }));
