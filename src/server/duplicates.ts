import type { StageId } from '@/lib/stages';
import type { Business } from '@/lib/types';
import { audit } from './audit';
import { getBusiness, orgSettings, rescore } from './businesses';
import type { Scope, Tx } from './db';
import { badRequest, notFound } from './errors';

export interface DuplicatePair {
  a_id: string;
  b_id: string;
  score: number;
  reasons: string[];
  status: string;
  created_at: string;
  a: DuplicateSide;
  b: DuplicateSide;
}
export type DuplicateSide = Business & { sources: string[]; activities: number; deals: number; follow_ups: number; analyses: number };

export async function listDuplicates(sql: Tx, o: { status?: 'open' | 'branch'; limit?: number; offset?: number } = {}): Promise<{ items: DuplicatePair[]; total: number }> {
  const where = sql`d.status = ${o.status ?? 'open'} and x.merged_into is null and y.merged_into is null`;
  const from = sql`from duplicate_candidates d join businesses x on x.id = d.a_id join businesses y on y.id = d.b_id where ${where}`;
  const [c] = await sql`select count(*)::int as n ${from}`;
  const pairs = await sql`select d.a_id, d.b_id, d.score, d.reasons, d.status, d.created_at ${from} order by d.score desc, d.created_at, d.a_id limit ${Math.min(o.limit ?? 20, 100)} offset ${o.offset ?? 0}`;
  const ids = [...new Set(pairs.flatMap((p) => [p.a_id as string, p.b_id as string]))];
  const extra = await sql`select b.id, (select coalesce(array_agg(distinct s.provider), '{}') from business_sources s where s.business_id = b.id) as sources,
      (select count(*)::int from activities a where a.business_id = b.id) as activities, (select count(*)::int from deals d where d.business_id = b.id) as deals,
      (select count(*)::int from follow_ups f where f.business_id = b.id and f.done_at is null) as follow_ups, (select count(*)::int from site_analyses s where s.business_id = b.id) as analyses
    from businesses b where b.id = any(${ids})`;
  const side = new Map<string, DuplicateSide>();
  for (const e of extra) side.set(e.id, { ...(await getBusiness(sql, e.id)), ...(e as object) } as DuplicateSide);
  return { items: pairs.map((p) => ({ ...p, a: side.get(p.a_id)!, b: side.get(p.b_id)! })) as unknown as DuplicatePair[], total: c!.n };
}

/**
 * Which of two stages describes the relationship better. A live conversation outranks "lost" and "later", and both
 * of those outrank a lead nobody has worked on. Do-not-contact always wins.
 */
const RANK: StageId[] = ['discovered', 'qualified', 'review', 'later', 'lost', 'contacted', 'replied', 'interested', 'meeting', 'proposal', 'negotiation', 'won', 'dnc'];
export const furtherStage = (a: StageId, b: StageId) => (RANK.indexOf(b) > RANK.indexOf(a) ? b : a);

/** Closes a pair without merging. "branch" records that both are the same company at different addresses. */
export async function resolveDuplicate(sql: Tx, scope: Scope, x: string, y: string, status: 'branch' | 'distinct') {
  const [a, b] = [x, y].sort() as [string, string];
  const [r] = await sql`update duplicate_candidates set status = ${status}, resolved_by = ${scope.userId}, resolved_at = now() where a_id = ${a} and b_id = ${b} and status in ('open', 'branch', 'distinct') returning a_id`;
  if (!r) throw notFound('Duplicate');
  await audit(sql, scope, `duplicate.${status}`, 'business', a, { other: b });
}

/** Tables whose rows simply move to the record that is kept. */
const CHILDREN = ['business_sources', 'activities', 'deals', 'follow_ups', 'message_drafts', 'site_analyses', 'analyst_reports', 'concepts', 'files'] as const;

/**
 * Joins two records of the same business. The kept record wins every conflict and only its empty fields are filled.
 * The other becomes a tombstone that points to it, so old links still resolve. Call inside a transaction.
 */
export async function mergeBusinesses(sql: Tx, scope: Scope, keepId: string, otherId: string) {
  if (keepId === otherId) throw badRequest('Choose two different records.');
  // Always lock in the same order, so two people merging the same pair cannot deadlock.
  const rows = await sql`select * from businesses where id = any(${[keepId, otherId]}) order by id for update`;
  const keep = rows.find((r) => r.id === keepId);
  const lose = rows.find((r) => r.id === otherId);
  if (!keep || !lose) throw notFound('Business');
  if (keep.merged_into || lose.merged_into) throw badRequest('One of these records was already merged.');
  if (keep.is_sample !== lose.is_sample) throw badRequest('Sample data cannot be merged with a real business.');

  // (org_id, provider, external_id) is unique per organisation, so moving a source can never collide with another.
  for (const t of CHILDREN) await sql`update ${sql(t)} set business_id = ${keepId} where business_id = ${otherId}`;

  const dnc = keep.do_not_contact || lose.do_not_contact || keep.stage === 'dnc' || lose.stage === 'dnc';
  if (dnc) await sql`update concept_links set revoked_at = now() where revoked_at is null and concept_id in (select id from concepts where business_id = ${keepId})`;
  const stage: StageId = dnc ? 'dnc' : furtherStage(keep.stage, lose.stage);
  const fromLoser = stage !== keep.stage;
  // A source with a retention limit does not allow its values to live on in a record that is kept for longer.
  const fill = !lose.retain_until || !!keep.retain_until;
  const site = fill && !keep.website_url && !!lose.website_url;
  await sql`update businesses k set
      stage = ${stage}, stage_changed_at = ${fromLoser ? lose.stage_changed_at : keep.stage_changed_at}, lost_reason = ${stage === 'lost' ? (fromLoser ? lose.lost_reason : keep.lost_reason) : null},
      do_not_contact = ${dnc}, dnc_reason = ${dnc ? (keep.dnc_reason ?? lose.dnc_reason ?? 'Marked by the team') : null},
      assigned_to = coalesce(k.assigned_to, l.assigned_to), discovered_at = least(k.discovered_at, l.discovered_at),
      tags = (select coalesce(array_agg(distinct t order by t), '{}') from unnest(k.tags || l.tags) t)
    from businesses l where k.id = ${keepId} and l.id = ${otherId}`;
  if (fill)
    await sql`update businesses k set
        trading_name = coalesce(k.trading_name, l.trading_name, case when lower(l.name) <> lower(k.name) then l.name end), industry = coalesce(k.industry, l.industry), category = coalesce(k.category, l.category),
        state = coalesce(k.state, l.state), city = coalesce(k.city, l.city), district = coalesce(k.district, l.district), postcode = coalesce(k.postcode, l.postcode), address = coalesce(k.address, l.address), geom = coalesce(k.geom, l.geom),
        email = coalesce(k.email, l.email), phone = coalesce(k.phone, l.phone), phone_norm = coalesce(k.phone_norm, l.phone_norm), whatsapp_url = coalesce(k.whatsapp_url, l.whatsapp_url), opening_hours = coalesce(k.opening_hours, l.opening_hours),
        rating = case when k.rating is null then l.rating else k.rating end, review_count = case when k.rating is null then coalesce(l.review_count, k.review_count) else k.review_count end,
        digital_maturity = coalesce(k.digital_maturity, l.digital_maturity), source_confidence = greatest(k.source_confidence, l.source_confidence), verified_at = greatest(k.verified_at, l.verified_at),
        socials = (select coalesce(jsonb_agg(s), '[]') from (select distinct on (s->>'url') s from jsonb_array_elements(k.socials || l.socials) s order by s->>'url') u)
        ${site ? sql`, website_url = l.website_url, website_domain = l.website_domain, website_status = l.website_status, website_checked_at = l.website_checked_at, website_checks = l.website_checks` : sql``}
        ${!site && keep.website_status === 'unknown' && !keep.website_url ? sql`, website_status = l.website_status, website_checked_at = l.website_checked_at, website_checks = l.website_checks` : sql``}
      from businesses l where k.id = ${keepId} and l.id = ${otherId}`;

  if (dnc) {
    // Contact details of both records now belong to a business that must not be contacted.
    for (const r of [keep, lose])
      for (const [kind, value] of [['phone', r.phone_norm], ['email', r.email], ['domain', r.website_domain]] as const)
        if (value) await sql`insert into suppressions (org_id, kind, value, reason, created_by) values (${scope.orgId}, ${kind}, ${value}, ${`Do not contact: ${keep.name}`}, ${scope.userId}) on conflict do nothing`;
    await sql`update follow_ups set done_at = now(), outcome = 'Cancelled: do not contact' where business_id = ${keepId} and done_at is null`;
    await sql`update message_drafts set status = 'discarded' where business_id = ${keepId} and status in ('draft', 'approved')`;
  }

  // Other possible duplicates of the removed record now concern the kept one.
  const [a, b] = [keepId, otherId].sort() as [string, string];
  await sql`insert into duplicate_candidates (org_id, a_id, b_id, score, reasons, status, resolved_by, resolved_at) values (${scope.orgId}, ${a}, ${b}, 1, '{}', 'merged', ${scope.userId}, now())
    on conflict (org_id, a_id, b_id) do update set status = 'merged', resolved_by = excluded.resolved_by, resolved_at = now()`;
  await sql`insert into duplicate_candidates (org_id, a_id, b_id, score, reasons, status, resolved_by, resolved_at)
    select org_id, least(other, ${keepId}::uuid), greatest(other, ${keepId}::uuid), score, reasons, status, resolved_by, resolved_at
    from (select d.*, case when d.a_id = ${otherId} then d.b_id else d.a_id end as other from duplicate_candidates d where ${otherId} in (d.a_id, d.b_id) and d.status <> 'merged') d
    where other <> ${keepId} on conflict do nothing`;
  await sql`delete from duplicate_candidates where ${otherId} in (a_id, b_id) and status <> 'merged'`;

  await sql`update businesses set merged_into = ${keepId} where id = ${otherId}`;
  await sql`update businesses set merged_into = ${keepId} where merged_into = ${otherId}`;
  await sql`insert into activities (org_id, business_id, type, body, meta, user_id) values (${scope.orgId}, ${keepId}, 'system', ${`Merged with a duplicate record, ${lose.name}.`}, ${sql.json({ merged: otherId, stage_from: keep.stage, stage_to: stage })}, ${scope.userId})`;
  await audit(sql, scope, 'lead.merged', 'business', keepId, { merged: otherId, name: lose.name, stage });
  await rescore(sql, scope, keepId, await orgSettings(sql, scope));
}
