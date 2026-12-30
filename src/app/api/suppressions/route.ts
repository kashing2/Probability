import { z } from 'zod';
import { cleanEmail, cleanUrl, domainOf, parsePhone } from '@/lib/normalize';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { setStage } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { badRequest } from '@/server/errors';

export const GET = route({ permission: 'data.read' }, ({ scope }) => withOrg(scope, async (sql) => ({ items: await sql`select id, kind, value, reason, created_at from suppressions order by created_at desc limit 500` })));

const body = z.object({ kind: z.enum(['phone', 'email', 'domain']), value: z.string().trim().min(3).max(300), reason: z.string().trim().max(200).optional() });
/** Adds a contact that must never be written to, and stops every lead that already uses it. */
export const POST = route({ permission: 'leads.write', body }, ({ scope, session, body: b }) =>
  withOrg(scope, async (sql) => {
    const value = b.kind === 'phone' ? parsePhone(b.value, session.org.country)?.e164 : b.kind === 'email' ? cleanEmail(b.value) : domainOf(cleanUrl(b.value));
    if (!value) throw badRequest(`That is not a valid ${b.kind === 'phone' ? 'phone number' : b.kind === 'email' ? 'email address' : 'web address'}.`);
    await sql`insert into suppressions (org_id, kind, value, reason, created_by) values (${scope.orgId}, ${b.kind}, ${value}, ${b.reason || null}, ${scope.userId}) on conflict do nothing`;
    await audit(sql, scope, 'suppression.added', 'suppression', undefined, { kind: b.kind });
    const hit = await sql`select id from businesses where merged_into is null and stage <> 'dnc' and ${b.kind === 'phone' ? sql`phone_norm = ${value}` : b.kind === 'email' ? sql`email = ${value}` : sql`website_domain = ${value}`}`;
    for (const h of hit) await setStage(sql, scope, h.id, 'dnc');
    return { stopped: hit.length };
  })
);
