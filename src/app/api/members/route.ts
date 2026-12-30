import { route } from '@/server/api';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope }) =>
  withOrg(scope, async (sql) => ({ items: await sql`select u.id, u.name, u.email, m.role from memberships m join users u on u.id = m.user_id order by u.name` }))
);
