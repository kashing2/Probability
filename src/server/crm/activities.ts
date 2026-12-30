import type { z } from 'zod';
import type { StageId } from '@/lib/stages';
import type { Activity } from '@/lib/types';
import { audit } from '../audit';
import { isSuppressed, orgSettings } from '../businesses';
import { json, type Scope, type Tx } from '../db';
import { AppError, badRequest, notFound } from '../errors';
import type { activityBody } from './schemas';

/** Refuses anything that amounts to contacting a business that asked not to be. Notes and incoming messages stay possible. */
export async function assertContactable(sql: Tx, businessId: string) {
  const [b] = await sql`select id, do_not_contact, phone_norm, email, website_domain from businesses where id = ${businessId} and merged_into is null`;
  if (!b) throw notFound('Business');
  if (b.do_not_contact) throw new AppError(409, 'This business is marked do not contact. Outgoing contact cannot be logged or planned.');
  if (await isSuppressed(sql, b as never)) throw new AppError(409, 'The phone, email or website of this business is on your do-not-contact list. Outgoing contact cannot be logged or planned.');
}

export type ActivityInput = z.output<typeof activityBody>;
export interface ActivityResult {
  id: string;
  /** Offered to the person, never applied by itself. */
  suggested_stage: StageId | null;
  notice: string | null;
}

export async function logActivity(sql: Tx, scope: Scope, businessId: string, a: ActivityInput, meta: object = {}): Promise<ActivityResult> {
  const direction = a.type === 'note' ? null : (a.direction ?? null);
  const [b] = await sql`select stage from businesses where id = ${businessId} and merged_into is null`;
  if (!b) throw notFound('Business');
  if (direction === 'out') await assertContactable(sql, businessId);
  const at = a.at ? new Date(a.at) : new Date();
  if (at.getTime() > Date.now() + 5 * 60_000) throw badRequest('This is in the future. Schedule a follow-up instead.');
  const [row] = await sql`insert into activities (org_id, business_id, type, direction, outcome, body, meta, user_id, at)
    values (${scope.orgId}, ${businessId}, ${a.type}, ${direction}, ${a.outcome ?? null}, ${a.body ?? null}, ${sql.json(json(meta))}, ${scope.userId}, ${at}) returning id`;
  await audit(sql, scope, 'activity.logged', 'business', businessId, { type: a.type, direction });
  const stage = b.stage as StageId;
  const suggested_stage: StageId | null =
    direction === 'in' && ['discovered', 'qualified', 'review', 'contacted', 'later'].includes(stage) ? 'replied'
      : direction === 'out' && a.type === 'meeting' && ['contacted', 'replied', 'interested'].includes(stage) ? 'meeting'
        : direction === 'out' && ['discovered', 'qualified', 'review'].includes(stage) ? 'contacted' : null;
  let notice: string | null = null;
  if (direction === 'out') {
    const { outreach } = await orgSettings(sql, scope);
    const [c] = await sql`select count(*)::int as n from activities where business_id = ${businessId} and direction = 'out' and at > coalesce((select max(at) from activities where business_id = ${businessId} and direction = 'in'), '-infinity')`;
    if (c!.n >= outreach.maxUnanswered) notice = `${c!.n} outgoing contacts without a logged reply. Your limit is ${outreach.maxUnanswered}.`;
  }
  return { id: row!.id, suggested_stage, notice };
}

export async function listActivities(sql: Tx, businessId: string, o: { before?: string; limit?: number } = {}): Promise<{ items: (Activity & { user_name: string | null })[]; more: boolean }> {
  if (!(await sql`select 1 from businesses where id = ${businessId}`).length) throw notFound('Business');
  const limit = Math.min(o.limit ?? 50, 200);
  const rows = await sql`select a.id, a.business_id, a.type, a.direction, a.outcome, a.body, a.meta, a.user_id, a.at, u.name as user_name from activities a left join users u on u.id = a.user_id
    where a.business_id = ${businessId} ${o.before ? sql`and a.at < ${o.before}` : sql``} order by a.at desc, a.id limit ${limit + 1}`;
  return { items: rows.slice(0, limit) as never, more: rows.length > limit };
}

/** Removes a wrong entry. Stage changes and system entries are history and stay. */
export async function removeActivity(sql: Tx, scope: Scope, id: string, anyone: boolean) {
  const [a] = await sql`select business_id, type, direction, user_id from activities where id = ${id}`;
  if (!a) throw notFound('Entry');
  if (['stage', 'system'].includes(a.type)) throw badRequest('This entry is part of the record and cannot be removed.');
  if (!anyone && a.user_id !== scope.userId) throw new AppError(403, 'Only the person who wrote this entry, or a manager, can remove it.');
  await sql`delete from activities where id = ${id}`;
  await audit(sql, scope, 'activity.removed', 'business', a.business_id, { type: a.type, direction: a.direction });
}
