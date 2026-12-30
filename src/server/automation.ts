import { CronExpressionParser } from 'cron-parser';
import { z } from 'zod';
import type { JobView, Schedule } from '@/lib/automation';
import { audit } from './audit';
import { system, json, withOrg, type Scope, type Tx } from './db';
import { criteriaSchema } from './discovery';
import { AppError, badRequest, notFound } from './errors';
import { enqueue } from './queue';

export const scheduleConfig = z.object({
  provider: z.string().max(40).default('overture'),
  criteria: criteriaSchema,
  maxNew: z.number().int().min(1).max(200).default(25),
  maxAnalyses: z.number().int().min(0).max(50).default(10),
  shortlist: z.number().int().min(1).max(25).default(10)
});
export const nextRun = (cron: string, tz: string, from = new Date()) => CronExpressionParser.parse(cron, { tz, currentDate: from }).next().toDate();

export const scheduleBody = z.object({
  name: z.string().trim().min(1, 'Give the schedule a name.').max(120),
  cron: z.string().trim().max(60).refine((c) => {
    try {
      // At most hourly. A discovery run is not something to repeat every minute.
      const it = CronExpressionParser.parse(c);
      const a = it.next().getTime();
      return c.split(/\s+/).length === 5 && it.next().getTime() - a >= 36e5;
    } catch {
      return false;
    }
  }, 'Choose a valid time, at most once an hour.'),
  config: scheduleConfig, enabled: z.boolean().default(true)
});

const COLS = (sql: Tx) => sql`id, name, cron, timezone, config, enabled, next_run_at, last_run_at`;
export const listSchedules = async (sql: Tx) => (await sql`select ${COLS(sql)} from schedules order by created_at`) as unknown as Schedule[];

export async function createSchedule(sql: Tx, scope: Scope, b: z.output<typeof scheduleBody>, timezone: string) {
  const [n] = await sql`select count(*)::int as n from schedules`;
  if (n!.n >= 20) throw badRequest('A workspace can have at most 20 schedules.');
  const [r] = await sql`insert into schedules (org_id, name, cron, timezone, config, enabled, next_run_at, created_by)
    values (${scope.orgId}, ${b.name}, ${b.cron}, ${timezone}, ${sql.json(json(b.config))}, ${b.enabled}, ${b.enabled ? nextRun(b.cron, timezone) : null}, ${scope.userId}) returning ${COLS(sql)}`;
  await audit(sql, scope, 'schedule.created', 'schedule', r!.id, { name: b.name });
  return r;
}
export async function updateSchedule(sql: Tx, scope: Scope, id: string, p: Partial<z.output<typeof scheduleBody>>) {
  const [s] = await sql`select * from schedules where id = ${id} for update`;
  if (!s) throw notFound('Schedule');
  const cron = p.cron ?? s.cron, enabled = p.enabled ?? s.enabled;
  const [r] = await sql`update schedules set name = ${p.name ?? s.name}, cron = ${cron}, config = ${sql.json(json(p.config ?? s.config))}, enabled = ${enabled},
    next_run_at = ${enabled ? nextRun(cron, s.timezone) : null} where id = ${id} returning ${COLS(sql)}`;
  await audit(sql, scope, p.enabled === undefined ? 'schedule.updated' : enabled ? 'schedule.resumed' : 'schedule.paused', 'schedule', id, { name: r!.name });
  return r;
}

/** Starts a schedule now. While one run is waiting or running, asking again returns that run. */
export async function runSchedule(scope: Scope, id: string) {
  const [s] = await withOrg(scope, (sql) => sql`select id from schedules where id = ${id}`);
  if (!s) throw notFound('Schedule');
  return { jobId: await enqueue('discovery_run', { scheduleId: id }, { orgId: scope.orgId, userId: scope.userId, scheduleId: id, dedupeKey: `schedule:${id}`, priority: 5, maxAttempts: 2 }) };
}

export async function listJobs(sql: Tx, o: { status?: string; limit: number }) {
  const items = await sql`select j.id, j.kind, j.status, j.attempts, j.max_attempts, j.progress, j.result, j.error, j.cancel_requested, j.created_at, j.started_at, j.finished_at,
      coalesce((select name from businesses b where b.id::text = j.payload->>'businessId'), (select name from schedules s where s.id = j.schedule_id), (select title from concepts c where c.id::text = j.payload->>'conceptId')) as subject
    from jobs j where ${o.status === 'active' ? sql`j.status in ('queued', 'running')` : o.status ? sql`j.status = ${o.status}` : sql`true`} order by (j.status in ('running', 'queued')) desc, j.created_at desc limit ${o.limit}`;
  const [c] = await sql`select count(*) filter (where status = 'queued')::int as queued, count(*) filter (where status = 'running')::int as running, count(*) filter (where status = 'failed' and finished_at > now() - interval '7 days')::int as failed from jobs`;
  return { items: items as unknown as JobView[], counts: c as { queued: number; running: number; failed: number } };
}

export async function cancelJob(sql: Tx, scope: Scope, id: string) {
  const [j] = await sql`select status, kind from jobs where id = ${id} for update`;
  if (!j) throw notFound('Job');
  if (j.status === 'queued') await sql`update jobs set status = 'cancelled', finished_at = now() where id = ${id}`;
  // A running job stops at its next checkpoint, so it never leaves half a record behind.
  else if (j.status === 'running') await sql`update jobs set cancel_requested = true where id = ${id}`;
  else throw new AppError(409, 'This job has already finished.');
  await audit(sql, scope, 'job.cancelled', 'job', id, { kind: j.kind });
}
export async function retryJob(scope: Scope, id: string) {
  const [j] = await withOrg(scope, (sql) => sql`select status, kind, payload, dedupe_key, schedule_id from jobs where id = ${id}`);
  if (!j) throw notFound('Job');
  if (j.status !== 'failed' && j.status !== 'cancelled') throw new AppError(409, 'Only a failed or cancelled job can be started again.');
  await withOrg(scope, (sql) => audit(sql, scope, 'job.retried', 'job', id, { kind: j.kind }));
  return { jobId: await enqueue(j.kind, j.payload, { orgId: scope.orgId, userId: scope.userId, dedupeKey: j.dedupe_key ?? undefined, scheduleId: j.schedule_id ?? undefined, priority: 5 }) };
}

/** Whether a worker is alive, so the interface can say why nothing is moving. Workers report every 20 seconds. */
export async function workerAlive(): Promise<boolean> {
  const [r] = await system`select exists (select 1 from worker_heartbeats where seen_at > now() - interval '90 seconds') as ok`;
  return r!.ok;
}
