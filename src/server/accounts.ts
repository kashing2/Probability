import { z } from 'zod';
import type { Role } from '@/lib/permissions';
import { createSession, hashPassword, newToken, sha256, signupOpen, verifyPassword } from './auth';
import { json, system, withOrg } from './db';
import { AppError } from './errors';
import { PORTFOLIO_SEED } from './seed-portfolio';

const password = z.string().min(10, 'Use at least 10 characters.').max(200);
export const signupBody = z.object({ name: z.string().trim().min(1).max(80), organisation: z.string().trim().min(1).max(120), email: z.email().max(254), password });
export const loginBody = z.object({ email: z.email().max(254), password: z.string().min(1).max(200) });
export const inviteBody = z.object({ token: z.string().min(20).max(100), name: z.string().trim().min(1).max(80), password });

type Meta = { ip?: string; userAgent?: string };
const DUMMY = 'scrypt$AAAAAAAAAAAAAAAAAAAAAA==$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';

/** Creates a user and their organisation. The first one on an installation also gets the founder's portfolio references. */
export async function signup(b: z.output<typeof signupBody>, meta: Meta) {
  if (!(await signupOpen())) throw new AppError(403, 'Sign-up is closed. Ask an administrator for an invitation.');
  const hash = await hashPassword(b.password);
  const ids = await system.begin(async (sql) => {
    // One lock, so two simultaneous first sign-ups cannot both pass the check above.
    await sql`select pg_advisory_xact_lock(727002)`;
    const [open] = await sql`select ${process.env.ALLOW_SIGNUP === 'true'} or not exists (select 1 from users) as ok`;
    if (!open!.ok) throw new AppError(403, 'Sign-up is closed. Ask an administrator for an invitation.');
    if ((await sql`select 1 from users where lower(email) = lower(${b.email})`).length) throw new AppError(409, 'An account with this email already exists. Sign in instead.');
    const [org] = await sql`insert into organizations (name, settings) values (${b.organisation}, ${sql.json({})}) returning id`;
    const [user] = await sql`insert into users (email, name, password_hash) values (${b.email.toLowerCase()}, ${b.name}, ${hash}) returning id`;
    await sql`insert into memberships (org_id, user_id, role) values (${org!.id}, ${user!.id}, 'owner')`;
    const [n] = await sql`select count(*)::int as orgs from organizations`;
    return { orgId: org!.id as string, userId: user!.id as string, first: n!.orgs === 1 };
  });
  await withOrg(ids, async (sql) => {
    // These are KODE Studio's projects. Another company's workspace must not start with them as its own.
    if (ids.first) for (const p of PORTFOLIO_SEED) await sql`insert into portfolio_projects ${sql({ ...p, org_id: ids.orgId })}`;
    await sql`insert into audit_logs (org_id, user_id, action, meta) values (${ids.orgId}, ${ids.userId}, 'org.created', ${sql.json(json({ name: b.organisation }))})`;
  });
  return createSession(ids.userId, ids.orgId, meta);
}

export async function login(b: z.output<typeof loginBody>, meta: Meta) {
  const [u] = await system`select id, password_hash from users where lower(email) = lower(${b.email})`;
  // Always do the same work, so response time does not reveal whether the account exists.
  const ok = await verifyPassword(b.password, u?.password_hash ?? DUMMY);
  if (!u || !ok) throw new AppError(401, 'That email and password do not match.');
  const [m] = await system`select org_id from memberships where user_id = ${u.id} order by created_at limit 1`;
  if (!m) throw new AppError(403, 'This account no longer belongs to an organisation.');
  return createSession(u.id, m.org_id, meta);
}

export async function readInvite(token: string) {
  const [i] = await system`select i.id, i.org_id, i.email, i.role, o.name as org_name from invites i join organizations o on o.id = i.org_id
    where i.token_hash = ${sha256(token)} and i.accepted_at is null and i.expires_at > now()`;
  return i ? { id: i.id as string, orgId: i.org_id as string, email: i.email as string, role: i.role as Role, orgName: i.org_name as string } : null;
}

export async function acceptInvite(b: z.output<typeof inviteBody>, meta: Meta) {
  const i = await readInvite(b.token);
  if (!i) throw new AppError(410, 'This invitation has expired or was already used.');
  const [existing] = await system`select id, password_hash from users where lower(email) = lower(${i.email})`;
  if (existing && !(await verifyPassword(b.password, existing.password_hash))) throw new AppError(401, 'You already have an account. Enter its current password to join.');
  const hash = existing ? null : await hashPassword(b.password);
  const userId = await system.begin(async (sql) => {
    const [used] = await sql`update invites set accepted_at = now() where id = ${i.id} and accepted_at is null returning id`;
    if (!used) throw new AppError(410, 'This invitation was already used.');
    const id = (existing?.id as string) ?? ((await sql`insert into users (email, name, password_hash) values (${i.email.toLowerCase()}, ${b.name}, ${hash!}) returning id`)[0]!.id as string);
    await sql`insert into memberships (org_id, user_id, role) values (${i.orgId}, ${id}, ${i.role}) on conflict (org_id, user_id) do nothing`;
    return id;
  });
  return createSession(userId, i.orgId, meta);
}

/** The token is shown once to the administrator, who passes it on. No email is sent. */
export async function createInvite(orgId: string, userId: string, email: string, role: Exclude<Role, 'owner'>) {
  const token = newToken();
  await withOrg({ orgId, userId }, (sql) =>
    sql`insert into invites (org_id, email, role, token_hash, created_by, expires_at) values (${orgId}, ${email.toLowerCase()}, ${role}, ${sha256(token)}, ${userId}, now() + interval '7 days')`
  );
  return token;
}

export const resetBody = z.object({ token: z.string().min(20).max(100), password });

/** Makes a link to choose a new password, valid for a day. Earlier links for the same person stop working. */
export async function createReset(userId: string, by: string | null) {
  const token = newToken();
  await system.begin(async (sql) => {
    await sql`delete from password_resets where user_id = ${userId} or expires_at < now()`;
    await sql`insert into password_resets (token_hash, user_id, created_by, expires_at) values (${sha256(token)}, ${userId}, ${by}, now() + interval '1 day')`;
  });
  return token;
}
export async function readReset(token: string) {
  const [r] = await system`select u.email from password_resets p join users u on u.id = p.user_id where p.token_hash = ${sha256(token)} and p.expires_at > now()`;
  return r ? { email: r.email as string } : null;
}
/** Sets the password and signs the person out everywhere, in case someone else was using the account. */
export async function resetPassword(b: z.output<typeof resetBody>) {
  const hash = await hashPassword(b.password);
  await system.begin(async (sql) => {
    const [r] = await sql`delete from password_resets where token_hash = ${sha256(b.token)} and expires_at > now() returning user_id`;
    if (!r) throw new AppError(410, 'This link has expired or was already used. Ask for a new one.');
    await sql`update users set password_hash = ${hash} where id = ${r.user_id}`;
    await sql`delete from sessions where user_id = ${r.user_id}`;
  });
}
