import { randomUUID } from 'node:crypto';
import { NextRequest } from 'next/server';
import { afterAll, describe, expect, it } from 'vitest';
import { POST as makeLink } from '@/app/api/members/[id]/reset/route';
import { login, readReset, resetPassword } from '@/server/accounts';
import { createSession, hashPassword, SESSION_COOKIE, sessionFromToken } from '@/server/auth';
import { closeDb, system } from '@/server/db';
import type { Role } from '@/lib/permissions';

afterAll(closeDb);
const OLD = 'the-old-password', NEW = 'the-new-password';
const org = async () => (await system`insert into organizations (name) values ('Reset') returning id`)[0]!.id as string;
async function person(orgId: string, role: Role) {
  const email = `${randomUUID()}@example.test`;
  const [u] = await system`insert into users (email, name, password_hash) values (${email}, 'Person', ${await hashPassword(OLD)}) returning id`;
  await system`insert into memberships (org_id, user_id, role) values (${orgId}, ${u!.id}, ${role})`;
  return { id: u!.id as string, email, token: (await createSession(u!.id, orgId, {})).token };
}
const ask = (as: { token: string }, id: string) =>
  makeLink(new NextRequest(`http://localhost/api/members/${id}/reset`, { method: 'POST', headers: { cookie: `${SESSION_COOKIE}=${as.token}` } }), { params: Promise.resolve({ id }) });

describe('password links', () => {
  it('work once, end every session and replace the old password', async () => {
    const o = await org();
    const [admin, sales] = [await person(o, 'admin'), await person(o, 'sales')];
    const first = ((await (await ask(admin, sales.id)).json()).url as string).split('/').pop()!;
    const token = ((await (await ask(admin, sales.id)).json()).url as string).split('/').pop()!;
    expect(await readReset(first)).toBeNull();
    expect(await readReset(token)).toEqual({ email: sales.email });
    await resetPassword({ token, password: NEW });
    expect(await sessionFromToken(sales.token)).toBeNull();
    await expect(login({ email: sales.email, password: OLD }, {})).rejects.toMatchObject({ status: 401 });
    await expect(login({ email: sales.email, password: NEW }, {})).resolves.toBeTruthy();
    await expect(resetPassword({ token, password: 'another-password' })).rejects.toMatchObject({ status: 410 });
  });
  it('cannot be used to take over an owner, someone in another workspace, or by staff', async () => {
    const [a, b] = [await org(), await org()];
    const [owner, admin, sales, outsider] = [await person(a, 'owner'), await person(a, 'admin'), await person(a, 'sales'), await person(b, 'sales')];
    expect((await ask(admin, owner.id)).status).toBe(403);
    expect((await ask(sales, admin.id)).status).toBe(403);
    expect((await ask(owner, outsider.id)).status).toBe(404);
    expect((await ask(owner, owner.id)).status).toBe(409);
    // Belongs to both: a reset here would open the other workspace too.
    await system`insert into memberships (org_id, user_id, role) values (${a}, ${outsider.id}, 'viewer')`;
    expect((await ask(owner, outsider.id)).status).toBe(409);
    expect(await system`select 1 from password_resets where user_id = any(${[owner.id, outsider.id, admin.id]})`).toHaveLength(0);
  });
});
