import { route } from '@/server/api';
import { listBusinesses } from '@/server/businesses';
import { listFollowUps, recommendations } from '@/server/crm/follow-ups';
import { system, withOrg } from '@/server/db';

/** One request for the start page. Every number is counted from records; nothing is estimated. */
export const GET = route({ permission: 'data.read' }, async ({ scope, session }) => {
  const [data] = await system`select rows, release, finished_at from dataset_syncs where dataset = 'overture' and status = 'succeeded' order by id desc limit 1`;
  return withOrg(scope, async (sql) => {
    const tz = session.org.timezone;
    const [stages, money, top, recs, due, reports, schedules, setup, jobs] = await Promise.all([
      sql`select stage, count(*)::int as n from businesses where merged_into is null and not is_sample group by stage`,
      sql`select coalesce(sum(d.value) filter (where d.status = 'open'), 0)::float8 as open, count(*) filter (where d.status = 'open')::int as open_n,
          coalesce(sum(d.value) filter (where d.status = 'won' and d.closed_at at time zone ${tz} >= date_trunc('month', now() at time zone ${tz})), 0)::float8 as won,
          count(*) filter (where d.status = 'won' and d.closed_at at time zone ${tz} >= date_trunc('month', now() at time zone ${tz}))::int as won_n
        from deals d join businesses b on b.id = d.business_id where not b.is_sample`,
      listBusinesses(sql, scope, { stage: ['discovered', 'qualified', 'review'], sort: 'score', limit: 8 }),
      recommendations(sql, scope, { limit: 6 }),
      listFollowUps(sql, scope, { to: new Date(Date.now() + 864e5).toISOString(), done: false, limit: 8 } as never),
      sql`select id, day, content, created_at from daily_reports order by created_at desc limit 1`,
      sql`select name, next_run_at from schedules where enabled and next_run_at is not null order by next_run_at limit 1`,
      sql`select exists (select 1 from businesses where not is_sample) as leads, exists (select 1 from site_analyses where status = 'done') as analysed, exists (select 1 from concepts) as concept,
          exists (select 1 from message_drafts) as drafted, exists (select 1 from follow_ups) as follow_up, exists (select 1 from schedules) as scheduled`,
      sql`select count(*) filter (where status in ('queued', 'running'))::int as active, count(*) filter (where status = 'failed' and finished_at > now() - interval '1 day')::int as failed from jobs`
    ]);
    return { stages, money: money[0], top: top.items, recommendations: recs, follow_ups: due, report: reports[0] ?? null, next_run: schedules[0] ?? null, setup: setup[0], jobs: jobs[0], listings: data ?? null };
  });
});
