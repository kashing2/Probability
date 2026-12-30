import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
import { cookies } from 'next/headers';
import { cache } from 'react';
import type { Role } from '@/lib/permissions';
import { system } from './db';
import { env } from './env';

const scryptAsync = promisify(scrypt) as (p: string, s: Buffer, n: number, o: object) => Promise<Buffer>;
const COST = { N: 2 ** 15, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };
export const SESSION_COOKIE = 'scout_session';
const SESSION_DAYS = 30;

export const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');
export const newToken = () => randomBytes(32).toString('base64url');

export async function hashPassword(password: string) {
  const salt = randomBytes(16);
  const key = await scryptAsync(password.normalize('NFKC'), salt, 32, COST);
  return `scrypt$${salt.toString('base64')}$${key.toString('base64')}`;
}

export async function verifyPassword(password: string, stored: string) {
  const [scheme, salt, key] = stored.split('$');
  if (scheme !== 'scrypt' || !salt || !key) return false;
  const expected = Buffer.from(key, 'base64');
  const actual = await scryptAsync(password.normalize('NFKC'), Buffer.from(salt, 'base64'), expected.length, COST);
  return timingSafeEqual(actual, expected);
}

export interface Session {
  userId: string;
  orgId: string;
  role: Role;
  name: string;
  email: string;
  org: { id: string; name: string; currency: string; timezone: string; country: string; settings: Record<string, unknown> };
}

export async function createSession(userId: string, orgId: string, meta: { ip?: string; userAgent?: string } = {}) {
  const token = newToken();
  const expires = new Date(Date.now() + SESSION_DAYS * 864e5);
  await system`insert into sessions ${system({
    token_hash: sha256(token),
    user_id: userId,
    org_id: orgId,
    expires_at: expires,
    ip: meta.ip ?? null,
    user_agent: meta.userAgent?.slice(0, 300) ?? null
  })}`;
  await system`update users set last_login_at = now() where id = ${userId}`;
  return { token, expires };
}

export const sessionCookie = (token: string, expires: Date) => ({
  name: SESSION_COOKIE,
  value: token,
  httpOnly: true,
  sameSite: 'lax' as const,
  secure: env.appUrl.startsWith('https://'),
  path: '/',
  expires
});

export async function sessionFromToken(token: string | undefined): Promise<Session | null> {
  if (!token) return null;
  const [r] = await system`
    select s.user_id, s.org_id, m.role, u.name, u.email, o.name as org_name, o.currency, o.timezone, o.country, o.settings
    from sessions s
    join users u on u.id = s.user_id
    join memberships m on m.user_id = s.user_id and m.org_id = s.org_id
    join organizations o on o.id = s.org_id
    where s.token_hash = ${sha256(token)} and s.expires_at > now()`;
  if (!r) return null;
  return {
    userId: r.user_id,
    orgId: r.org_id,
    role: r.role,
    name: r.name,
    email: r.email,
    org: { id: r.org_id, name: r.org_name, currency: r.currency, timezone: r.timezone, country: r.country, settings: r.settings }
  };
}

/** The signed-in session for the current request, or null. Cached per request. */
export const getSession = cache(async () => sessionFromToken((await cookies()).get(SESSION_COOKIE)?.value));

/** Sign-up is open for the first account, then only when ALLOW_SIGNUP=true. */
export async function signupOpen() {
  if (env.allowSignup) return true;
  const [r] = await system`select exists (select 1 from users) as any`;
  return !r!.any;
}
