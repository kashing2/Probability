import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { createBusiness, listBusinesses } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { businessBody, businessQuery } from '@/server/schemas';

export const GET = route({ permission: 'data.read', query: businessQuery }, ({ scope, query }) => withOrg(scope, (sql) => listBusinesses(sql, scope, query)));

export const POST = route({ permission: 'leads.write', body: businessBody }, ({ scope, body }) =>
  withOrg(scope, async (sql) => {
    const r = await createBusiness(sql, scope, body, { provider: 'manual', attribution: 'Entered by your team' });
    await audit(sql, scope, r.status === 'created' ? 'lead.created' : 'lead.matched', 'business', r.id, { source: 'manual' });
    return r;
  })
);
