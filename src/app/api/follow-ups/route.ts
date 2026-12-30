import { route } from '@/server/api';
import { createFollowUp, listFollowUps } from '@/server/crm/follow-ups';
import { followUpBody, followUpQuery } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read', query: followUpQuery }, ({ scope, query }) => withOrg(scope, (sql) => listFollowUps(sql, scope, query)));
export const POST = route({ permission: 'leads.write', body: followUpBody }, ({ scope, body }) => withOrg(scope, async (sql) => ({ id: await createFollowUp(sql, scope, body) })));
