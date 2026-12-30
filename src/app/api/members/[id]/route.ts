import { z } from 'zod';
import type { Role } from '@/lib/permissions';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { system, withOrg, type Scope, type Tx } from '@/server/db';
import { AppError, forbidden, notFound } from '@/server/errors';

/** Rules that keep a workspace manageable: only owners touch owners, and one owner always remains. */
async function check(sql: Tx, scope: Scope, actor: Role, id: string) {
  // Locks every owner row, so two owners cannot remove each other at the same moment.
  const owners = await sql`select user_id from memberships where role = 'owner' order by user_id for update`;
  const [m] = await sql`select role from memberships where user_id = ${id} for update`;
  if (!m) throw notFound('Team member');
  if (m.role === 'owner' && actor !== 'owner') throw forbidden('Only an owner can change another owner.');
  if (m.role === 'owner' && owners.length === 1) throw new AppError(409, 'A workspace needs at least one owner. Make someone else owner first.');
  return m.role as Role;
}

const body = z.object({ role: z.enum(['owner', 'admin', 'manager', 'sales', 'viewer']) });
export const PATCH = route({ permission: 'team.write', body }, ({ scope, session, params, body }) =>
  withOrg(scope, async (sql) => {
    if (body.role === 'owner' && session.role !== 'owner') throw forbidden('Only an owner can make someone an owner.');
    const from = await check(sql, scope, session.role, params.id!);
    await sql`update memberships set role = ${body.role} where user_id = ${params.id!}`;
    await audit(sql, scope, 'team.role_changed', 'user', params.id, { from, to: body.role });
  })
);
export const DELETE = route({ permission: 'team.write' }, async ({ scope, session, params }) => {
  await withOrg(scope, async (sql) => {
    await check(sql, scope, session.role, params.id!);
    await sql`update businesses set assigned_to = null where assigned_to = ${params.id!}`;
    await sql`update follow_ups set assigned_to = null where assigned_to = ${params.id!} and done_at is null`;
    await sql`delete from memberships where user_id = ${params.id!}`;
    await audit(sql, scope, 'team.removed', 'user', params.id);
  });
  await system`delete from sessions where user_id = ${params.id!} and org_id = ${scope.orgId}`;
});
