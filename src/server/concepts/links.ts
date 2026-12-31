import { audit } from '../audit';
import { newToken, sha256 } from '../auth';
import { getBusiness } from '../businesses';
import { system, type Scope, type Tx } from '../db';
import { env } from '../env';
import { AppError, notFound } from '../errors';
import { getConcept } from './service';

export const listLinks = (sql: Tx, conceptId: string) =>
  sql`select l.id, l.label, l.expires_at, l.revoked_at, l.views, l.last_viewed_at, l.created_at, u.name as created_by,
      case when l.revoked_at is not null then 'revoked' when l.expires_at <= now() then 'expired' else 'active' end as status
    from concept_links l left join users u on u.id = l.created_by where l.concept_id = ${conceptId} order by l.created_at desc`;

/** The address is returned once. Only its hash is stored, so nobody can read a working link out of the database. */
export async function createLink(sql: Tx, scope: Scope, conceptId: string, i: { days: number; label?: string }) {
  const c = await getConcept(sql, conceptId);
  const b = await getBusiness(sql, c.business_id);
  if (b.do_not_contact) throw new AppError(409, 'This business asked not to be contacted, so its concept cannot be shared.');
  const token = newToken();
  const expires = new Date(Date.now() + i.days * 864e5);
  const [l] = await sql`insert into concept_links (org_id, concept_id, token_hash, label, expires_at, created_by)
    values (${scope.orgId}, ${conceptId}, ${sha256(token)}, ${i.label || null}, ${expires}, ${scope.userId}) returning id`;
  await audit(sql, scope, 'concept.link_created', 'concept', conceptId, { link: l!.id, expires: expires.toISOString(), label: i.label ?? null });
  return { id: l!.id as string, url: `${env.appUrl.replace(/\/$/, '')}/p/${token}`, expires_at: expires.toISOString() };
}

export async function revokeLink(sql: Tx, scope: Scope, conceptId: string, linkId: string) {
  const [l] = await sql`update concept_links set revoked_at = coalesce(revoked_at, now()) where id = ${linkId} and concept_id = ${conceptId} returning id`;
  if (!l) throw notFound('Link');
  await audit(sql, scope, 'concept.link_revoked', 'concept', conceptId, { link: linkId });
}

/** Finds the concept behind a public address. Null for anything that is not a link in force; callers must not say why. */
export async function resolveLink(token: string): Promise<{ linkId: string; conceptId: string; scope: Scope } | null> {
  if (!/^[\w-]{43}$/.test(token)) return null;
  const [l] = await system`select id, org_id, concept_id from concept_links where token_hash = ${sha256(token)} and revoked_at is null and expires_at > now()`;
  return l ? { linkId: l.id, conceptId: l.concept_id, scope: { orgId: l.org_id, userId: null } } : null;
}
export const countView = (linkId: string) => system`update concept_links set views = views + 1, last_viewed_at = now() where id = ${linkId}`;
