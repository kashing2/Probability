import { z } from 'zod';
import { createInvite } from '@/server/accounts';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { withOrg } from '@/server/db';
import { env } from '@/server/env';
import { AppError } from '@/server/errors';

export const GET = route({ permission: 'team.write' }, ({ scope }) => withOrg(scope, async (sql) => ({ items: await sql`select id, email, role, created_at, expires_at from invites where accepted_at is null and expires_at > now() order by created_at desc` })));

const body = z.object({ email: z.email('Enter an email address.').max(254), role: z.enum(['admin', 'manager', 'sales', 'viewer']) });
/** Returns a link to pass on. KODE SCOUT does not send it. */
export const POST = route({ permission: 'team.write', body, limit: 20 }, async ({ scope, body }) => {
  await withOrg(scope, async (sql) => {
    if ((await sql`select 1 from memberships m join users u on u.id = m.user_id where lower(u.email) = lower(${body.email})`).length) throw new AppError(409, 'This person is already in your team.');
    await sql`delete from invites where lower(email) = lower(${body.email}) and accepted_at is null`;
    await audit(sql, scope, 'team.invited', 'invite', undefined, { role: body.role });
  });
  return { url: `${env.appUrl}/invite/${await createInvite(scope.orgId, scope.userId!, body.email, body.role)}` };
});
