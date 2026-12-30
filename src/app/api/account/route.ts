import { z } from 'zod';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { hashPassword, SESSION_COOKIE, sha256, verifyPassword } from '@/server/auth';
import { system, withOrg } from '@/server/db';
import { AppError } from '@/server/errors';
import { rateLimit } from '@/server/ratelimit';

const body = z.object({ name: z.string().trim().min(1).max(80).optional(), current: z.string().max(200).optional(), password: z.string().min(10, 'Use at least 10 characters.').max(200).optional() });
/** Changing the password ends every other session of this person. */
export const PATCH = route({ permission: 'data.read', body, limit: 20 }, async ({ req, scope, body: b }) => {
  if (b.name) await system`update users set name = ${b.name} where id = ${scope.userId}`;
  if (b.password) {
    await rateLimit(`password:${scope.userId}`, 5, 900);
    const [u] = await system`select password_hash from users where id = ${scope.userId}`;
    if (!(await verifyPassword(b.current ?? '', u!.password_hash))) throw new AppError(403, 'The current password is not right.');
    await system`update users set password_hash = ${await hashPassword(b.password)} where id = ${scope.userId}`;
    await system`delete from sessions where user_id = ${scope.userId} and token_hash <> ${sha256(req.cookies.get(SESSION_COOKIE)?.value ?? '')}`;
    await withOrg(scope, (sql) => audit(sql, scope, 'account.password_changed', 'user', scope.userId!));
  }
});
