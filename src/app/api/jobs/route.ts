import { z } from 'zod';
import { route } from '@/server/api';
import { listJobs, workerAlive } from '@/server/automation';
import { withOrg } from '@/server/db';

const query = z.object({ status: z.enum(['active', 'queued', 'running', 'succeeded', 'failed', 'cancelled']).optional(), limit: z.coerce.number().int().min(1).max(100).default(30) });
export const GET = route({ permission: 'data.read', query }, async ({ scope, query }) => ({ ...(await withOrg(scope, (sql) => listJobs(sql, query))), worker_alive: await workerAlive() }));
