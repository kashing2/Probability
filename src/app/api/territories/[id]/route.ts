import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';

export const DELETE = route({ permission: 'leads.write' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const [r] = await sql`delete from saved_searches where id = ${params.id!} and kind = 'territory' returning name`;
    if (!r) throw notFound('Territory');
    await audit(sql, scope, 'territory.deleted', 'saved_search', params.id, { name: r.name });
  })
);
