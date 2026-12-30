import { route } from '@/server/api';
import { getBusiness } from '@/server/businesses';
import { winLead } from '@/server/crm/deals';
import { wonBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

/** Marks the lead as won together with the final value of its deals. */
export const POST = route({ permission: 'leads.write', body: wonBody }, ({ scope, params, body }) =>
  withOrg(scope, async (sql) => {
    await winLead(sql, scope, params.id!, body);
    return getBusiness(sql, params.id!);
  })
);
