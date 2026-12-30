import { route } from '@/server/api';
import { deleteDeal, updateDeal } from '@/server/crm/deals';
import { dealPatch } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

export const PATCH = route({ permission: 'leads.write', body: dealPatch }, ({ scope, params, body }) => withOrg(scope, (sql) => updateDeal(sql, scope, params.id!, body)));
export const DELETE = route({ permission: 'leads.write' }, ({ scope, params }) => withOrg(scope, (sql) => deleteDeal(sql, scope, params.id!)));
