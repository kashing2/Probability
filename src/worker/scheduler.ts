import { nextRun } from '@/server/automation';
import { system } from '@/server/db';
import { enqueue } from '@/server/queue';

/** Queues one discovery run per due schedule. The row lock and dedupe key stop two workers from starting the same run. */
export async function tickSchedules(now = new Date()) {
  const due = await system.begin(async (sql) => {
    const rows = await sql`select id, org_id, cron, timezone, created_by from schedules where enabled and next_run_at <= ${now} for update skip locked`;
    for (const s of rows) await sql`update schedules set next_run_at = ${nextRun(s.cron, s.timezone, now)}, last_run_at = ${now} where id = ${s.id}`;
    return rows;
  });
  for (const s of due) await enqueue('discovery_run', { scheduleId: s.id }, { orgId: s.org_id, userId: s.created_by, scheduleId: s.id, dedupeKey: `schedule:${s.id}`, maxAttempts: 2 });
  return due.length;
}

/** Clean-up runs once a day, whichever worker notices first. */
export async function tickRetention() {
  const [r] = await system`select 1 from jobs where kind = 'retention' and created_at > now() - interval '24 hours' limit 1`;
  if (!r) await enqueue('retention', {}, { orgId: null, dedupeKey: 'retention', priority: -10, maxAttempts: 2 });
}

export const heartbeat = (worker: string) => system`insert into worker_heartbeats (id) values (${worker}) on conflict (id) do update set seen_at = now()`;
