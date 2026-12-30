import { CronExpressionParser } from 'cron-parser';
import { system } from '@/server/db';
import { enqueue } from '@/server/queue';

export const nextRun = (cron: string, tz: string, from = new Date()) => CronExpressionParser.parse(cron, { tz, currentDate: from }).next().toDate();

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
