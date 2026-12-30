import type { z } from 'zod';
import { audit } from '../audit';
import { orgSettings, rescore, setStage } from '../businesses';
import type { Scope, Tx } from '../db';
import { badRequest } from '../errors';
import type { bulkBody } from './schemas';

export type BulkInput = z.output<typeof bulkBody>;
export interface BulkResult {
  changed: number;
  /** Do-not-contact leads that were left alone. */
  skipped_dnc: number;
  /** Storage keys to remove once the transaction has committed. */
  files: string[];
}

/** Ids outside the organisation, or already merged away, are ignored because row-level security never shows them. */
export async function bulkUpdate(sql: Tx, scope: Scope, b: BulkInput): Promise<BulkResult> {
  const live = sql`id = any(${b.ids}) and merged_into is null`;
  const done = async (action: string, changed: number, meta: object = {}, more: Partial<BulkResult> = {}): Promise<BulkResult> => {
    if (changed) await audit(sql, scope, action, 'business', undefined, { count: changed, ids: b.ids, ...meta });
    return { changed, skipped_dnc: 0, files: [], ...more };
  };
  if (b.action === 'assign') {
    if (b.assigned_to && !(await sql`select 1 from memberships where user_id = ${b.assigned_to}`).length) throw badRequest('That person is not in your team.');
    const r = await sql`update businesses set assigned_to = ${b.assigned_to} where ${live} and assigned_to is distinct from ${b.assigned_to} returning id`;
    return done('leads.assigned', r.length, { assigned_to: b.assigned_to });
  }
  if (b.action === 'add_tags') {
    const r = await sql`update businesses set tags = (select array_agg(distinct t order by t) from unnest(tags || ${b.tags}::text[]) t) where ${live} and not tags @> ${b.tags}::text[] returning id`;
    return done('leads.tagged', r.length, { added: b.tags });
  }
  if (b.action === 'remove_tags') {
    const r = await sql`update businesses set tags = (select coalesce(array_agg(t order by t), '{}') from unnest(tags) t where t <> all(${b.tags}::text[])) where ${live} and tags && ${b.tags}::text[] returning id`;
    return done('leads.tagged', r.length, { removed: b.tags });
  }
  if (b.action === 'stage') {
    if (b.stage === 'won') throw badRequest('Mark leads as won one at a time, so that the final deal value is recorded.');
    if (b.stage === 'lost' && !b.lost_reason) throw badRequest('Choose a reason before marking leads as lost.');
    const rows = await sql`select id, stage from businesses where ${live} order by id for update`;
    // Lifting "do not contact" is a decision about one business. It never happens as a side effect of a bulk move.
    const dnc = b.stage === 'dnc' ? [] : rows.filter((r) => r.stage === 'dnc');
    const move = rows.filter((r) => r.stage !== b.stage && !dnc.includes(r));
    for (const r of move) await setStage(sql, scope, r.id, b.stage, { lostReason: b.lost_reason });
    return done('leads.stage', move.length, { stage: b.stage }, { skipped_dnc: dnc.length });
  }
  if (b.action === 'rescore') {
    const rows = await sql`select id from businesses where ${live}`;
    const settings = await orgSettings(sql, scope);
    for (const r of rows) await rescore(sql, scope, r.id, settings);
    return done('leads.rescored', rows.length);
  }
  const files = await sql`select storage_key from files where business_id = any(${b.ids}) or analysis_id in (select id from site_analyses where business_id = any(${b.ids})) or concept_id in (select id from concepts where business_id = any(${b.ids}))`;
  const gone = await sql`delete from businesses where ${live} returning id, name`;
  return done('leads.deleted', gone.length, { files: files.length, names: gone.slice(0, 50).map((g) => g.name) }, { files: files.map((f) => f.storage_key as string) });
}
