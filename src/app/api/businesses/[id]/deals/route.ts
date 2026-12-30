import { route } from '@/server/api';
import { createDeal, listDeals } from '@/server/crm/deals';
import { dealBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, async (sql) => ({ items: await listDeals(sql, params.id!) })));
export const POST = route({ permission: 'leads.write', body: dealBody }, ({ scope, params, body }) => withOrg(scope, (sql) => createDeal(sql, scope, params.id!, body)));
