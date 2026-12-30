import { route } from '@/server/api';
import { deleteFollowUp, updateFollowUp } from '@/server/crm/follow-ups';
import { followUpPatch } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

export const PATCH = route({ permission: 'leads.write', body: followUpPatch }, ({ scope, params, body }) => withOrg(scope, (sql) => updateFollowUp(sql, scope, params.id!, body)));
export const DELETE = route({ permission: 'leads.write' }, ({ scope, params }) => withOrg(scope, (sql) => deleteFollowUp(sql, scope, params.id!)));
