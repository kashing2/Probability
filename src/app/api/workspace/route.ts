import { z } from 'zod';
import { route } from '@/server/api';
import { SESSION_COOKIE, verifyPassword } from '@/server/auth';
import { system, withOrg } from '@/server/db';
import { AppError, forbidden } from '@/server/errors';
import { storage } from '@/server/storage';

const body = z.object({ confirm: z.string().max(200), password: z.string().max(200) });
/** Deletes the workspace and everything in it. Needs the owner, the workspace name and the password. */
export const DELETE = route({ permission: 'settings.write', body, limit: 5 }, async ({ scope, session, body: b }) => {
  if (session.role !== 'owner') throw forbidden('Only an owner can delete the workspace.');
  if (b.confirm.trim() !== session.org.name) throw new AppError(400, 'Type the workspace name exactly as shown.');
  const [u] = await system`select password_hash from users where id = ${scope.userId}`;
  if (!(await verifyPassword(b.password, u!.password_hash))) throw new AppError(403, 'The password is not right.');
  const keys = await withOrg(scope, (sql) => sql`select storage_key from files`);
  await system.begin(async (sql) => {
    const people = await sql`select user_id from memberships where org_id = ${scope.orgId}`;
    await sql`delete from organizations where id = ${scope.orgId}`;
    // People who belong to no other workspace have no further reason to be on record.
    await sql`delete from users u where id = any(${people.map((p) => p.user_id as string)}) and not exists (select 1 from memberships m where m.user_id = u.id)`;
  });
  await Promise.all(keys.map((k) => storage.delete(k.storage_key as string)));
  return new Response(JSON.stringify({ ok: true }), { headers: { 'content-type': 'application/json', 'set-cookie': `${SESSION_COOKIE}=; Path=/; Max-Age=0; HttpOnly; SameSite=Lax` } });
});
