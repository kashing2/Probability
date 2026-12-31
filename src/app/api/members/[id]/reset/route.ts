import { createReset } from '@/server/accounts';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { system, withOrg } from '@/server/db';
import { env } from '@/server/env';
import { AppError, forbidden, notFound } from '@/server/errors';

/** Whoever holds the link can sign in as this person, so the rules are the strictest in the team settings. */
export const POST = route({ permission: 'team.write', limit: 10 }, async ({ scope, session, params }) => {
  const id = params.id!;
  if (id === scope.userId) throw new AppError(409, 'Change your own password under Your account.');
  await withOrg(scope, async (sql) => {
    const [m] = await sql`select role from memberships where user_id = ${id}`;
    if (!m) throw notFound('Team member');
    if (m.role === 'owner' && session.role !== 'owner') throw forbidden('Only an owner can reset the password of another owner.');
    const [elsewhere] = await system`select 1 from memberships where user_id = ${id} and org_id <> ${scope.orgId} limit 1`;
    if (elsewhere) throw new AppError(409, 'This person also belongs to another workspace, so their password cannot be reset from here.');
    await audit(sql, scope, 'team.password_link_created', 'user', id);
  });
  return { url: `${env.appUrl.replace(/\/$/, '')}/reset/${await createReset(id, scope.userId)}` };
});
