import { z } from 'zod';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';

const query = z.object({ before: z.coerce.number().int().positive().optional() });
export const GET = route({ permission: 'audit.read', query }, ({ scope, query }) =>
  withOrg(scope, async (sql) => ({ items: await sql`select a.id, a.action, a.entity, a.entity_id, a.meta, a.at, u.name as user_name, b.name as business_name from audit_logs a left join users u on u.id = a.user_id
      left join businesses b on a.entity = 'business' and b.id::text = a.entity_id where ${query.before ? sql`a.id < ${query.before}` : sql`true`} order by a.id desc limit 50` }))
);
