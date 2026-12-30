import { z } from 'zod';
import { route } from '@/server/api';
import { cancelJob, retryJob } from '@/server/automation';
import { withOrg } from '@/server/db';

const body = z.object({ action: z.enum(['cancel', 'retry']) });
export const POST = route({ permission: 'leads.write', body, limit: 60 }, ({ scope, params, body }) => (body.action === 'cancel' ? withOrg(scope, async (sql) => { await cancelJob(sql, scope, params.id!); }) : retryJob(scope, params.id!)));
