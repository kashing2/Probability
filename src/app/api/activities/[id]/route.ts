import { can } from '@/lib/permissions';
import { route } from '@/server/api';
import { removeActivity } from '@/server/crm/activities';
import { withOrg } from '@/server/db';

export const DELETE = route({ permission: 'leads.write' }, ({ scope, session, params }) => withOrg(scope, (sql) => removeActivity(sql, scope, params.id!, can(session.role, 'leads.delete'))));
