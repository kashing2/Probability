import { json, system } from '@/server/db';
import { Cancelled, PermanentError, type JobContext, type JobHandler } from './types';

const STALE_SECONDS = 180;

export interface JobRow {
  id: string;
  org_id: string | null;
  kind: string;
  payload: Record<string, unknown>;
  attempts: number;
  max_attempts: number;
  schedule_id: string | null;
  created_by: string | null;
}

/** Takes the next ready job. SKIP LOCKED lets any number of workers share the queue without doing a job twice. */
export async function claim(kinds: string[]): Promise<JobRow | null> {
  const [j] = await system`
    update jobs set status = 'running', attempts = attempts + 1, started_at = now(), heartbeat_at = now(), error = null
    where id = (select id from jobs where status = 'queued' and run_after <= now() and kind = any(${kinds}) order by priority desc, run_after for update skip locked limit 1)
    returning id, org_id, kind, payload, attempts, max_attempts, schedule_id, created_by`;
  return (j as unknown as JobRow) ?? null;
}

/** Puts back jobs whose worker died. */
export async function recoverStale() {
  await system`update jobs set status = case when attempts >= max_attempts then 'failed' else 'queued' end, error = 'The worker stopped before finishing.',
      finished_at = case when attempts >= max_attempts then now() end
    where status = 'running' and heartbeat_at < now() - make_interval(secs => ${STALE_SECONDS})`;
}

export async function run(j: JobRow, handler: JobHandler | undefined) {
  const beat = setInterval(() => void system`update jobs set heartbeat_at = now() where id = ${j.id}`.catch(() => {}), 30_000);
  const ctx: JobContext = {
    id: j.id, kind: j.kind, payload: j.payload, attempt: j.attempts, scheduleId: j.schedule_id,
    scope: j.org_id ? { orgId: j.org_id, userId: j.created_by } : null,
    async progress(message, done, total) {
      const [r] = await system`update jobs set progress = ${system.json(json({ message, done, total }))}, heartbeat_at = now() where id = ${j.id} returning cancel_requested`;
      if (!r || r.cancel_requested) throw new Cancelled();
    }
  };
  try {
    if (!handler) throw new PermanentError(`No handler for "${j.kind}".`);
    const result = (await handler(ctx)) ?? {};
    await system`update jobs set status = 'succeeded', result = ${system.json(json(result))}, finished_at = now() where id = ${j.id}`;
    return 'succeeded';
  } catch (e) {
    if (e instanceof Cancelled) {
      await system`update jobs set status = 'cancelled', finished_at = now() where id = ${j.id}`;
      return 'cancelled';
    }
    const message = (e instanceof Error ? e.message : String(e)).slice(0, 1000);
    const retry = !(e instanceof PermanentError) && j.attempts < j.max_attempts;
    console.error(`[worker] ${j.kind} ${j.id} attempt ${j.attempts}: ${message}`);
    await system`update jobs set status = ${retry ? 'queued' : 'failed'}, error = ${message}, run_after = now() + make_interval(secs => ${20 * 3 ** (j.attempts - 1)}), finished_at = ${retry ? null : new Date()} where id = ${j.id}`;
    return retry ? 'retrying' : 'failed';
  } finally {
    clearInterval(beat);
  }
}
