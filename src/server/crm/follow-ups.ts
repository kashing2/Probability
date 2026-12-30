import type { z } from 'zod';
import type { FollowUp } from '@/lib/types';
import { recommend, type RecLead, type Recommendation, ANSWERED, HIGH_SCORE } from '@/lib/recommendations';
import { audit } from '../audit';
import { orgSettings } from '../businesses';
import type { Scope, Tx } from '../db';
import { badRequest, notFound } from '../errors';
import { assertContactable, logActivity } from './activities';
import type { followUpBody, followUpPatch, followUpQuery } from './schemas';

export type FollowUpRow = FollowUp & { business_name: string; stage: string; is_sample: boolean; do_not_contact: boolean; phone: string | null; assignee_name: string | null };

export async function listFollowUps(sql: Tx, scope: Scope, q: z.output<typeof followUpQuery>): Promise<{ items: FollowUpRow[]; counts: { overdue: number; today: number } }> {
  const mine = q.assigned === 'none' ? sql`and f.assigned_to is null` : q.assigned === 'me' ? sql`and f.assigned_to = ${scope.userId}` : q.assigned ? sql`and f.assigned_to = ${q.assigned}` : sql``;
  const items = await sql`select f.id, f.business_id, f.kind, f.title, f.due_at, f.assigned_to, f.done_at, f.outcome, b.name as business_name, b.stage, b.is_sample, b.do_not_contact, b.phone, u.name as assignee_name
    from follow_ups f join businesses b on b.id = f.business_id left join users u on u.id = f.assigned_to
    where true ${mine}
      ${q.business_id ? sql`and f.business_id = ${q.business_id}` : sql``}
      ${q.from ? sql`and f.due_at >= ${q.from}` : sql``} ${q.to ? sql`and f.due_at < ${q.to}` : sql``}
      ${q.overdue ? sql`and f.due_at < now() and f.done_at is null` : sql``}
      ${q.done === undefined ? sql`` : q.done ? sql`and f.done_at is not null` : sql`and f.done_at is null`}
    order by ${q.done ? sql`f.done_at desc` : sql`f.due_at, f.id`} limit ${q.limit ?? 500}`;
  const [c] = await sql`select count(*) filter (where f.due_at < now())::int as overdue,
      count(*) filter (where f.due_at >= now() and f.due_at < (date_trunc('day', now() at time zone 'Asia/Kuala_Lumpur') + interval '1 day') at time zone 'Asia/Kuala_Lumpur')::int as today
    from follow_ups f where f.done_at is null ${mine}`;
  return { items: items as never, counts: c as never };
}

async function member(sql: Tx, id: string | null | undefined) {
  if (id && !(await sql`select 1 from memberships where user_id = ${id}`).length) throw badRequest('That person is not in your team.');
}

export async function createFollowUp(sql: Tx, scope: Scope, b: z.output<typeof followUpBody>): Promise<string> {
  // An internal task does not contact anyone. Everything else does.
  if (b.kind !== 'task') await assertContactable(sql, b.business_id);
  else if (!(await sql`select 1 from businesses where id = ${b.business_id} and merged_into is null`).length) throw notFound('Business');
  await member(sql, b.assigned_to);
  const [r] = await sql`insert into follow_ups (org_id, business_id, kind, title, due_at, assigned_to, created_by)
    values (${scope.orgId}, ${b.business_id}, ${b.kind}, ${b.title}, ${b.due_at}, ${b.assigned_to === undefined ? scope.userId : b.assigned_to}, ${scope.userId}) returning id`;
  await audit(sql, scope, 'follow_up.created', 'follow_up', r!.id, { business: b.business_id, kind: b.kind, due_at: b.due_at });
  return r!.id;
}

export async function updateFollowUp(sql: Tx, scope: Scope, id: string, p: z.output<typeof followUpPatch>): Promise<{ id: string; next_id: string | null }> {
  const [cur] = await sql`select * from follow_ups where id = ${id} for update`;
  if (!cur) throw notFound('Follow-up');
  await member(sql, p.assigned_to);
  const set: Record<string, unknown> = {};
  for (const k of ['kind', 'title', 'due_at', 'assigned_to'] as const) if (p[k] !== undefined) set[k] = p[k];
  if (p.outcome !== undefined) set.outcome = p.outcome;
  const finishing = p.done === true && !cur.done_at;
  if (finishing) set.done_at = new Date();
  if (p.done === false) Object.assign(set, { done_at: null, outcome: null });
  if (Object.keys(set).length) {
    await sql`update follow_ups set ${sql(set as never)} where id = ${id}`;
    await audit(sql, scope, finishing ? 'follow_up.completed' : p.done === false ? 'follow_up.reopened' : p.due_at ? 'follow_up.rescheduled' : 'follow_up.updated', 'follow_up', id, { business: cur.business_id, outcome: p.outcome, due_at: p.due_at });
  }
  if (finishing && p.log) {
    const kind = p.kind ?? cur.kind;
    const body = [p.title ?? cur.title, p.note].filter(Boolean).join('\n');
    if (kind === 'task') await logActivity(sql, scope, cur.business_id, { type: 'note', body: `Done: ${body}`, outcome: p.outcome }, { follow_up: id });
    else await logActivity(sql, scope, cur.business_id, { type: kind, direction: 'out', outcome: p.outcome, body }, { follow_up: id });
  }
  const next_id = p.next ? await createFollowUp(sql, scope, { ...p.next, business_id: cur.business_id, assigned_to: p.next.assigned_to === undefined ? cur.assigned_to : p.next.assigned_to }) : null;
  return { id, next_id };
}

export async function deleteFollowUp(sql: Tx, scope: Scope, id: string) {
  const [f] = await sql`delete from follow_ups where id = ${id} returning business_id, title`;
  if (!f) throw notFound('Follow-up');
  await audit(sql, scope, 'follow_up.deleted', 'follow_up', id, { business: f.business_id, title: f.title });
}

/** Loads the facts the rules need. Leads on the do-not-contact list, in either form, never reach the rules. */
export async function recommendations(sql: Tx, scope: Scope, o: { assigned?: string; limit?: number } = {}, now = new Date()): Promise<Recommendation[]> {
  const settings = await orgSettings(sql, scope);
  const who = o.assigned === 'me' ? scope.userId : o.assigned && o.assigned !== 'none' ? o.assigned : null;
  const rows = await sql`
    with lead as (
      select b.* from businesses b where b.merged_into is null and not b.do_not_contact and b.stage not in ('won', 'lost', 'dnc')
        ${who ? sql`and (b.assigned_to = ${who} or b.assigned_to is null)` : sql``}
        and (b.stage not in ('discovered', 'qualified', 'review') or b.opportunity_score >= ${HIGH_SCORE} or exists (select 1 from follow_ups f where f.business_id = b.id and f.done_at is null)
          or exists (select 1 from activities a where a.business_id = b.id and a.direction = 'in'))
        and not exists (select 1 from suppressions s where (s.kind = 'phone' and s.value = b.phone_norm) or (s.kind = 'email' and s.value = b.email) or (s.kind = 'domain' and s.value = b.website_domain))
      order by b.opportunity_score desc nulls last limit 2000)
    select b.id, b.name, b.stage, b.stage_changed_at, b.opportunity_score, b.do_not_contact, b.is_sample, b.phone, b.whatsapp_url, b.email, jsonb_array_length(b.socials) as socials,
      o.at as out_at, o.type as out_type, i.at as in_at, i.type as in_type, u.n as unanswered, u.first as first_unanswered_at, f.id as f_id, f.due_at as f_at, f.kind as f_kind, f.title as f_title
    from lead b
      left join lateral (select at, type from activities a where a.business_id = b.id and a.direction = 'out' order by at desc limit 1) o on true
      left join lateral (select at, type from activities a where a.business_id = b.id and (a.direction = 'in' or a.outcome = any(${ANSWERED})) order by at desc limit 1) i on true
      left join lateral (select count(*)::int as n, min(at) as first from activities a where a.business_id = b.id and a.direction = 'out' and (a.outcome is null or a.outcome <> all(${ANSWERED})) and a.at > coalesce(i.at, '-infinity')) u on true
      left join lateral (select id, due_at, kind, title from follow_ups f where f.business_id = b.id and f.done_at is null order by due_at limit 1) f on true`;
  const iso = (d: Date | null) => (d ? new Date(d).toISOString() : null);
  const leads: RecLead[] = rows.map((r) => ({
    id: r.id, name: r.name, stage: r.stage, stage_changed_at: iso(r.stage_changed_at)!, opportunity_score: r.opportunity_score, do_not_contact: r.do_not_contact, is_sample: r.is_sample,
    channels: [r.phone && 'phone', r.whatsapp_url && 'whatsapp', r.email && 'email', r.socials > 0 && 'social'].filter(Boolean) as RecLead['channels'],
    last_out: r.out_at ? { at: iso(r.out_at)!, type: r.out_type } : null, last_in: r.in_at ? { at: iso(r.in_at)!, type: r.in_type } : null,
    unanswered: r.unanswered, first_unanswered_at: iso(r.first_unanswered_at), next_follow_up: r.f_id ? { id: r.f_id, at: iso(r.f_at)!, kind: r.f_kind, title: r.f_title } : null
  }));
  return recommend(leads, settings.outreach, now, o.limit ?? 25);
}
