import { z } from 'zod';
import { route } from '@/server/api';
import { listActivities, logActivity } from '@/server/crm/activities';
import { activityBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

const query = z.object({ before: z.iso.datetime({ offset: true }).optional(), limit: z.coerce.number().int().min(1).max(200).optional() });

export const GET = route({ permission: 'data.read', query }, ({ scope, params, query }) => withOrg(scope, (sql) => listActivities(sql, params.id!, query)));
export const POST = route({ permission: 'leads.write', body: activityBody }, ({ scope, params, body }) => withOrg(scope, (sql) => logActivity(sql, scope, params.id!, body)));
