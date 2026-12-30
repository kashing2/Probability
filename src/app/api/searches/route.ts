import { z } from 'zod';
import { route } from '@/server/api';
import { json, withOrg } from '@/server/db';
import { criteriaSchema } from '@/server/discovery';

export const GET = route({ permission: 'data.read' }, ({ scope }) => withOrg(scope, async (sql) => ({ items: await sql`select id, name, criteria, created_at from saved_searches where kind = 'search' order by created_at desc limit 100` })));

const body = z.object({ name: z.string().trim().min(1, 'Give the search a name.').max(120), criteria: criteriaSchema });
export const POST = route({ permission: 'leads.write', body }, ({ scope, body }) =>
  withOrg(scope, async (sql) => (await sql`insert into saved_searches (org_id, name, kind, criteria, created_by) values (${scope.orgId}, ${body.name}, 'search', ${sql.json(json(body.criteria))}, ${scope.userId}) returning id, name`)[0])
);
