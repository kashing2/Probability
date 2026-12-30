import { z } from 'zod';
import { can } from '@/lib/permissions';
import { route } from '@/server/api';
import { viewBody } from '@/server/crm/schemas';
import { json, withOrg } from '@/server/db';
import { AppError, notFound } from '@/server/errors';

export const GET = route({ permission: 'data.read' }, ({ scope }) =>
  withOrg(scope, async (sql) => ({ items: await sql`select id, name, criteria, created_by, created_at from saved_searches where kind = 'view' order by lower(name)` }))
);
export const POST = route({ permission: 'leads.write', body: viewBody }, ({ scope, body }) =>
  withOrg(scope, async (sql) => (await sql`insert into saved_searches (org_id, name, kind, criteria, created_by) values (${scope.orgId}, ${body.name}, 'view', ${sql.json(json(body.criteria))}, ${scope.userId}) returning id, name, criteria, created_by`)[0])
);
export const DELETE = route({ permission: 'leads.write', query: z.object({ id: z.uuid() }) }, ({ scope, session, query }) =>
  withOrg(scope, async (sql) => {
    const [v] = await sql`select created_by from saved_searches where id = ${query.id} and kind = 'view'`;
    if (!v) throw notFound('View');
    if (v.created_by !== scope.userId && !can(session.role, 'leads.delete')) throw new AppError(403, 'Only the person who saved this view, or a manager, can delete it.');
    await sql`delete from saved_searches where id = ${query.id}`;
  })
);
