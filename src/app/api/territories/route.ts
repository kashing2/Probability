import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { json, withOrg } from '@/server/db';
import { territoryBody } from '@/server/map-schemas';

export const GET = route({ permission: 'data.read' }, ({ scope }) =>
  withOrg(scope, async (sql) => ({ items: await sql`select id, name, criteria, created_at from saved_searches where kind = 'territory' order by lower(name), created_at limit 200` }))
);

export const POST = route({ permission: 'leads.write', body: territoryBody }, ({ scope, body }) =>
  withOrg(scope, async (sql) => {
    const [r] = await sql`insert into saved_searches (org_id, name, kind, criteria, created_by) values (${scope.orgId}, ${body.name}, 'territory', ${sql.json(json(body.criteria))}, ${scope.userId}) returning id, name, criteria, created_at`;
    await audit(sql, scope, 'territory.created', 'saved_search', r!.id, { name: body.name });
    return r;
  })
);
