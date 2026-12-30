import { randomUUID } from 'node:crypto';
import { system, type Scope } from '@/server/db';
import type { Role } from '@/lib/permissions';

/** A fresh organisation with one member. Each test makes its own, so tests cannot see each other's data. */
export async function makeOrg(role: Role = 'owner', settings: object = {}): Promise<Scope & { userId: string }> {
  const [org] = await system`insert into organizations (name, settings) values ('Test org', ${system.json(settings as never)}) returning id`;
  const [user] = await system`insert into users (email, name, password_hash) values (${`${randomUUID()}@example.test`}, 'Tester', 'x') returning id`;
  await system`insert into memberships (org_id, user_id, role) values (${org!.id}, ${user!.id}, ${role})`;
  return { orgId: org!.id, userId: user!.id };
}
