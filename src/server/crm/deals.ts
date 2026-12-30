import type { z } from 'zod';
import type { StageId } from '@/lib/stages';
import type { Deal } from '@/lib/types';
import { audit } from '../audit';
import { setStage } from '../businesses';
import type { Scope, Tx } from '../db';
import { badRequest, notFound } from '../errors';
import type { dealBody, dealPatch, wonBody } from './schemas';

/** expected_close is a calendar day, so it is returned as text rather than an instant in some time zone. */
const columns = (sql: Tx) => sql`d.id, d.business_id, d.title, d.service, d.value::float8 as value, d.status, d.expected_close::text as expected_close, d.closed_at, d.lost_reason, d.owner_id, d.created_at`;

export async function listDeals(sql: Tx, businessId: string): Promise<Deal[]> {
  if (!(await sql`select 1 from businesses where id = ${businessId}`).length) throw notFound('Business');
  return (await sql`select ${columns(sql)} from deals d where d.business_id = ${businessId} order by (d.status = 'open') desc, d.created_at desc`) as unknown as Deal[];
}
async function member(sql: Tx, id: string | null | undefined) {
  if (id && !(await sql`select 1 from memberships where user_id = ${id}`).length) throw badRequest('That person is not in your team.');
}

export async function createDeal(sql: Tx, scope: Scope, businessId: string, b: z.output<typeof dealBody>): Promise<Deal> {
  if (!(await sql`select 1 from businesses where id = ${businessId} and merged_into is null`).length) throw notFound('Business');
  await member(sql, b.owner_id);
  const [d] = await sql`insert into deals as d (org_id, business_id, title, service, value, expected_close, owner_id)
    values (${scope.orgId}, ${businessId}, ${b.title}, ${b.service ?? null}, ${b.value}, ${b.expected_close ?? null}, ${b.owner_id === undefined ? scope.userId : b.owner_id}) returning ${columns(sql)}`;
  await audit(sql, scope, 'deal.created', 'deal', d!.id, { business: businessId, value: b.value });
  return d as unknown as Deal;
}

export async function updateDeal(sql: Tx, scope: Scope, id: string, p: z.output<typeof dealPatch>): Promise<{ deal: Deal; suggested_stage: StageId | null }> {
  const [cur] = await sql`select d.*, b.stage from deals d join businesses b on b.id = d.business_id where d.id = ${id} for update of d`;
  if (!cur) throw notFound('Deal');
  await member(sql, p.owner_id);
  const set: Record<string, unknown> = {};
  for (const k of ['title', 'service', 'value', 'expected_close', 'owner_id'] as const) if (p[k] !== undefined) set[k] = p[k];
  if (p.status && p.status !== cur.status) {
    if (p.status === 'lost' && !p.lost_reason) throw badRequest('Choose a reason before marking a deal as lost.');
    Object.assign(set, { status: p.status, closed_at: p.status === 'open' ? null : new Date(), lost_reason: p.status === 'lost' ? p.lost_reason : null });
  }
  if (Object.keys(set).length) {
    await sql`update deals set ${sql(set as never)} where id = ${id}`;
    await audit(sql, scope, p.status && p.status !== cur.status ? `deal.${p.status === 'open' ? 'reopened' : p.status}` : 'deal.updated', 'deal', id, { business: cur.business_id, fields: Object.keys(set), value: p.value ?? Number(cur.value) });
  }
  const [d] = await sql`select ${columns(sql)} from deals d where d.id = ${id}`;
  return { deal: d as unknown as Deal, suggested_stage: p.status === 'won' && cur.stage !== 'won' && cur.stage !== 'dnc' ? 'won' : null };
}

export async function deleteDeal(sql: Tx, scope: Scope, id: string) {
  const [d] = await sql`delete from deals where id = ${id} returning business_id, title, value::float8 as value`;
  if (!d) throw notFound('Deal');
  await audit(sql, scope, 'deal.deleted', 'deal', id, { business: d.business_id, title: d.title, value: d.value });
}

/** Marks a lead as won and records what it was worth in the same transaction, so revenue is never missing. */
export async function winLead(sql: Tx, scope: Scope, businessId: string, b: z.output<typeof wonBody>) {
  for (const d of b.deals) {
    const [r] = await sql`update deals set value = ${d.value} where id = ${d.id} and business_id = ${businessId} and status = 'open' returning id`;
    if (!r) throw badRequest('One of these deals was changed by someone else. Reload and try again.');
  }
  if (b.new_deal) await createDeal(sql, scope, businessId, { ...b.new_deal, owner_id: scope.userId });
  const [open] = await sql`select count(*)::int as n from deals where business_id = ${businessId} and status in ('open', 'won')`;
  if (!open!.n) throw badRequest('Enter the final deal value.');
  await setStage(sql, scope, businessId, 'won', { position: b.position });
}
