import { z } from 'zod';
import { rate, type Analytics, type Performance } from '@/lib/analytics';
import { addDays, addMonths, DAY, klDay, startOfDay, weekStart } from '@/lib/dates';
import { TZ } from '@/lib/format';
import { ANSWERED } from '@/lib/recommendations';
import { FUNNEL, SCORE_BANDS, scoreBand, WEBSITE_STATUS, type StageId, type WebsiteStatus } from '@/lib/stages';
import { orgSettings } from './businesses';
import type { Scope, Tx } from './db';

const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use a date like 2026-12-31.').refine((v) => !Number.isNaN(Date.parse(v)) && new Date(v).toISOString().startsWith(v), 'That date does not exist.');
const text = z.string().max(60).optional().transform((v) => v || undefined);
export const analyticsQuery = z
  .object({ from: day.optional(), to: day.optional(), state: text, industry: text, person: z.union([z.literal(''), z.literal('none'), z.uuid()]).optional().transform((v) => v || undefined), source: text, service: text, samples: z.stringbool().default(false) })
  .refine((q) => !q.from || !q.to || q.from <= q.to, 'The start date is after the end date.')
  .refine((q) => !q.from || Date.parse(q.to ?? klDay()) - Date.parse(q.from) < 3660 * DAY, 'Choose a period of ten years or less.');
export type AnalyticsQuery = z.output<typeof analyticsQuery>;

const at = (s: StageId) => FUNNEL.indexOf(s);

/** Definitions of every figure are in src/lib/analytics.ts, which is also what the page shows. */
export async function analytics(sql: Tx, scope: Scope, q: AnalyticsQuery): Promise<Analytics> {
  const to = q.to ?? klDay();
  const filtered = !!(q.state || q.industry || q.person || q.source || q.service);
  const where = sql`b.merged_into is null
    ${q.state ? sql`and b.state = ${q.state}` : sql``} ${q.industry ? sql`and b.industry = ${q.industry}` : sql``} ${q.source ? sql`and b.acquisition_source = ${q.source}` : sql``}
    ${q.person === 'none' ? sql`and b.assigned_to is null` : q.person ? sql`and b.assigned_to = ${q.person}` : sql``}
    ${q.service ? sql`and case when exists (select 1 from deals x where x.business_id = b.id) then exists (select 1 from deals x where x.business_id = b.id and x.service = ${q.service}) else ${q.service} = any(b.recommended_services) end` : sql``}`;
  const real = q.samples ? sql`` : sql`and not b.is_sample`;
  const dealWhere = q.service ? sql`and d.service = ${q.service}` : sql``;

  // One row per lead with everything the figures need, so that each of them is a plain count over the same rows.
  // reach = the furthest funnel stage. A win only counts while it stands: a card dropped on Won by mistake and moved back does not.
  const facts = sql`with h as (
      select business_id, max(greatest(array_position(${FUNNEL}::text[], meta->>'to'), array_position(${FUNNEL}::text[], meta->>'from'))) - 1 as reached, max(at) filter (where meta->>'to' = 'won') as won_at
      from activities where type = 'stage' group by 1
    ), c as (
      select business_id, bool_or(direction = 'out') as contacted, bool_or(direction = 'in' or outcome = any(${ANSWERED})) as replied, bool_or(type = 'meeting') as met
      from activities where type not in ('note', 'stage', 'system') group by 1
    ), w as (
      select d.business_id, min(d.closed_at) as won_at, sum(d.value) filter (where true ${dealWhere}) as revenue from deals d where d.status = 'won' group by 1
    ), f as (
      select business_id from follow_ups where done_at is not null and coalesce(outcome, '') not like 'Cancelled%' group by 1
    ), l as materialized (
      select b.id, coalesce(b.state, '') as state, coalesce(b.industry, '') as industry, b.website_status, b.opportunity_score as score, b.stage, b.lost_reason, b.discovered_at, b.verified_at is not null as verified,
        coalesce(w.revenue, 0)::float8 as revenue, f.business_id is not null as followed, x.won, case when x.won then coalesce(w.won_at, h.won_at, b.stage_changed_at) end as won_at,
        case when x.won then ${at('won')}::int else least(${at('negotiation')}::int, greatest(0, array_position(${FUNNEL}::text[], b.stage) - 1, h.reached,
          case when c.contacted then ${at('contacted')}::int end, case when c.replied then ${at('replied')}::int end, case when c.met then ${at('meeting')}::int end)) end as reach
      from businesses b left join h on h.business_id = b.id left join c on c.business_id = b.id left join w on w.business_id = b.id left join f on f.business_id = b.id
        cross join lateral (select b.stage = 'won' or w.business_id is not null as won) x
      where ${where} ${real})`;

  let from = q.from ?? null;
  if (!from) {
    const [first] = await sql`${facts} select least(min(discovered_at), min(won_at)) as at from l`;
    from = first!.at ? klDay(first!.at as Date) : null;
    if (from && from > to) from = to;
  }
  const start = startOfDay(from ?? to), end = startOfDay(addDays(to, 1));
  const within = (c: string) => sql`${sql(c)} >= ${start} and ${sql(c)} < ${end}`;
  const rows = (query: ReturnType<typeof sql>) => sql`(select coalesce(json_agg(row_to_json(x)), '[]') from (${query}) x)`;
  const perform = (c: 'industry' | 'state') => rows(sql`select ${sql(c)} as id, count(*)::int as leads, count(*) filter (where reach >= ${at('contacted')}::int)::int as contacted, count(*) filter (where won)::int as won, sum(revenue) as revenue
    from k group by 1 order by revenue desc, won desc, leads desc, 1`);

  // k: the leads discovered in the period. m: deals closed in it or still open, with the stage of their lead.
  const [r] = await sql`${facts}, k as (select * from l where ${within('discovered_at')}),
    m as (select d.value::float8 as value, coalesce(d.service, '') as service, d.status, d.closed_at, l.stage from deals d join l on l.id = d.business_id
      where (d.status = 'open' or (d.status = 'won' and ${within('d.closed_at')})) ${dealWhere}),
    y as (select won_at, greatest(0, extract(epoch from won_at - discovered_at) / 86400) as days from l where won and ${within('won_at')})
    select ${rows(sql`select reach, count(*)::int as n from k group by 1`)} as reach,
      (select count(*)::int from k where verified) as verified,
      ${rows(sql`select coalesce(lost_reason, 'No reason given') as reason, count(*)::int as n from k where stage = 'lost' and not won group by 1 order by 2 desc, 1`)} as lost,
      ${rows(sql`select website_status as id, count(*)::int as n from k group by 1`)} as website,
      ${rows(sql`select score, count(*)::int as n from k group by 1`)} as scores,
      ${perform('industry')} as industries, ${perform('state')} as states,
      ${rows(sql`select followed, count(*)::int as n, count(*) filter (where reach >= ${at('replied')}::int)::int as replied, count(*) filter (where won)::int as won from k where reach >= ${at('contacted')}::int group by 1`)} as groups,
      ${rows(sql`select stage, sum(value) as value, count(*)::int as deals from m where status = 'open' group by 1`)} as open,
      ${rows(sql`select service as id, coalesce(sum(value) filter (where status = 'won'), 0) as revenue, count(*) filter (where status = 'won')::int as won, coalesce(sum(value) filter (where status = 'open'), 0) as open from m group by 1 order by revenue desc, open desc, 1`)} as services,
      (select json_build_object('n', count(*), 'q', percentile_cont(array[0.25, 0.5, 0.75]) within group (order by days)) from y) as cycle,
      ${rows(sql`select day::text as day, sum(a)::int as discovered, sum(w)::int as won, sum(v) as revenue from (
        select (discovered_at at time zone ${TZ})::date as day, 1 as a, 0 as w, 0::float8 as v from k
        union all select (won_at at time zone ${TZ})::date, 0, 1, 0 from y
        union all select (closed_at at time zone ${TZ})::date, 0, 0, value from m where status = 'won') x group by 1`)} as daily,
      (select coalesce(sum(cost_usd), 0)::float8 from usage_events where ${within('at')}) as usd,
      ${q.samples ? sql`0` : sql`(select count(*)::int from businesses b where b.is_sample and ${within('b.discovered_at')} and ${where})`} as hidden` as unknown as [Raw];

  const reached = FUNNEL.map((stage, i) => ({ stage, n: sum(r.reach.filter((x) => x.reach >= i), (x) => x.n) }));
  const n = (s: StageId) => reached[at(s)]!.n;
  const discovered = n('discovered'), lost = sum(r.lost, (x) => x.n);
  const group = (followed: boolean) => { const g = r.groups.find((x) => x.followed === followed); return { leads: g?.n ?? 0, reply: rate(g?.replied ?? 0, g?.n ?? 0), won: rate(g?.won ?? 0, g?.n ?? 0) }; };
  const deals = sum(r.services, (x) => x.won), revenue = sum(r.services, (x) => x.revenue);
  const [low, median, high] = r.cycle.q ?? [null, null, null];

  const days = from ? Math.round((end.getTime() - start.getTime()) / DAY) : 0;
  const unit = days <= 45 ? 'day' : days <= 200 ? 'week' : 'month';
  const bucket = (d: string) => (unit === 'day' ? d : unit === 'week' ? weekStart(d) : `${d.slice(0, 7)}-01`);
  const points = new Map<string, { discovered: number; won: number; revenue: number }>();
  if (from) for (let d = bucket(from); d <= to; d = unit === 'day' ? addDays(d, 1) : unit === 'week' ? addDays(d, 7) : addMonths(d, 1)) points.set(d, { discovered: 0, won: 0, revenue: 0 });
  for (const d of r.daily) { const p = points.get(bucket(d.day)); if (p) { p.discovered += d.discovered; p.won += d.won; p.revenue += d.revenue; } }

  const perMonth = (await orgSettings(sql, scope)).acquisitionCostPerMonth;
  // Costs belong to the whole organisation. Splitting them over a filtered part of the leads would be a guess.
  const cost: Analytics['money']['cost'] = filtered ? { reason: 'filtered' } : perMonth === null ? { reason: 'not_configured' } : !from ? { reason: 'no_period' } : (() => {
    const total = monthsBetween(from, to) * perMonth;
    return { reason: null, total, perLead: discovered ? total / discovered : null, perWon: r.cycle.n ? total / r.cycle.n : null };
  })();

  return {
    period: { from, to, days },
    samples: { included: q.samples, excluded: r.hidden },
    leads: {
      discovered, verified: r.verified, qualified: n('qualified'), funnel: reached,
      contact: rate(n('contacted'), discovered), reply: rate(n('replied'), n('contacted')), meeting: rate(n('meeting'), n('contacted')), proposal: rate(n('won'), n('proposal')), closing: rate(n('won'), n('won') + lost),
      lost: r.lost,
      website: (Object.keys(WEBSITE_STATUS) as WebsiteStatus[]).map((id) => ({ id, n: r.website.find((w) => w.id === id)?.n ?? 0 })),
      bands: [...SCORE_BANDS.map((b) => b.id as string), 'none'].map((id) => ({ id, n: sum(r.scores.filter((x) => (x.score === null ? 'none' : scoreBand(x.score).id) === id), (x) => x.n) })),
      industries: r.industries, states: r.states,
      followUps: { with: group(true), without: group(false) }
    },
    money: {
      revenue, deals, averageDeal: deals ? revenue / deals : null, won: r.cycle.n,
      open: { value: sum(r.open, (x) => x.value), deals: sum(r.open, (x) => x.deals), stages: ([...FUNNEL, 'later', 'lost', 'dnc'] as StageId[]).flatMap((stage) => r.open.filter((o) => o.stage === stage)) },
      services: r.services,
      cycle: { median, low, high, n: r.cycle.n },
      cost, meteredUsd: filtered ? null : r.usd
    },
    series: { unit, points: [...points].map(([start, p]) => ({ start, ...p })) }
  };
}

interface Raw {
  reach: { reach: number; n: number }[]; verified: number; hidden: number; usd: number;
  lost: { reason: string; n: number }[]; website: { id: string; n: number }[]; scores: { score: number | null; n: number }[];
  industries: Performance[]; states: Performance[]; groups: { followed: boolean; n: number; replied: number; won: number }[];
  open: { stage: StageId; value: number; deals: number }[]; services: { id: string; revenue: number; won: number; open: number }[];
  cycle: { n: number; q: [number, number, number] | null };
  daily: { day: string; discovered: number; won: number; revenue: number }[];
}
const sum = <T,>(rows: T[], of: (r: T) => number) => rows.reduce((t, r) => t + of(r), 0);

/** Months covered by whole days, each day worth its share of its own month: 1 to 28 February is exactly one. */
export function monthsBetween(from: string, to: string) {
  let sum = 0;
  for (let m = `${from.slice(0, 7)}-01`; m <= to; m = addMonths(m, 1)) {
    const next = addMonths(m, 1), a = m > from ? m : from, last = addDays(next, -1), b = last < to ? last : to;
    sum += (Date.parse(b) - Date.parse(a) + DAY) / (Date.parse(next) - Date.parse(m));
  }
  return sum;
}
