import { json, system } from './db';

export const JOB_KINDS = ['analyze_site', 'concept_screenshots', 'concept_export', 'discovery_run', 'dataset_sync', 'retention', 'rescore'] as const;
export type JobKind = (typeof JOB_KINDS)[number];

export interface EnqueueOptions {
  orgId: string | null;
  userId?: string | null;
  /** Jobs with the same key are not queued twice while one is waiting or running. */
  dedupeKey?: string;
  priority?: number;
  maxAttempts?: number;
  scheduleId?: string;
  runAfter?: Date;
}

/** Adds a job and wakes the worker. Returns the id of the new job, or of the identical one already waiting. */
export async function enqueue(kind: JobKind, payload: object, o: EnqueueOptions): Promise<string> {
  const [row] = await system`
    insert into jobs (org_id, kind, payload, dedupe_key, priority, max_attempts, schedule_id, created_by, run_after)
    values (${o.orgId}, ${kind}, ${system.json(json(payload))}, ${o.dedupeKey ?? null}, ${o.priority ?? 0}, ${o.maxAttempts ?? 3},
      ${o.scheduleId ?? null}, ${o.userId ?? null}, ${o.runAfter ?? new Date()})
    on conflict do nothing returning id`;
  if (row) {
    await system`select pg_notify('scout_jobs', ${kind})`;
    return row.id;
  }
  const [existing] = await system`select id from jobs where org_id is not distinct from ${o.orgId} and dedupe_key = ${o.dedupeKey ?? ''} and status in ('queued','running')`;
  // The earlier job can finish between the two statements; queue again in that case.
  return existing ? existing.id : enqueue(kind, payload, o);
}
