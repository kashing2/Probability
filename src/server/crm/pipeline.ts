import { STAGE_IDS, type StageId } from '@/lib/stages';
import type { Business } from '@/lib/types';
import { businessWhere, type BusinessFilters } from '../businesses';
import type { Scope, Tx } from '../db';

export type PipelineCard = Pick<Business, 'id' | 'name' | 'city' | 'district' | 'state' | 'opportunity_score' | 'score_confidence' | 'stage' | 'stage_changed_at' | 'board_position' | 'assigned_to' | 'tags' | 'is_sample' | 'do_not_contact' | 'lost_reason'> & {
  open_value: number;
  won_value: number;
  next_follow_up: string | null;
};
export interface PipelineColumn {
  stage: StageId;
  /** Totals cover every matching lead in the stage, not only the cards that were sent. */
  count: number;
  value: number;
  /** How much of both is invented sample records, so that a headline number can leave them out. */
  samples: number;
  sample_value: number;
  items: PipelineCard[];
}
export type BoardSort = 'manual' | 'score' | 'recent' | 'value';

export async function pipeline(sql: Tx, scope: Scope, f: BusinessFilters, o: { sort?: BoardSort; limit?: number; offset?: number } = {}): Promise<PipelineColumn[]> {
  const where = businessWhere(sql, f, scope);
  const wanted = f.stage?.length ? STAGE_IDS.filter((s) => f.stage!.includes(s)) : [...STAGE_IDS];
  const order = { manual: sql`c.board_position, c.id`, score: sql`c.opportunity_score desc nulls last, c.id`, recent: sql`c.stage_changed_at desc, c.id`, value: sql`c.open_value desc, c.id` }[o.sort ?? 'manual'];
  const [totals, cards] = await Promise.all([
    sql`select b.stage, count(*)::int as n, coalesce(sum(v.open), 0)::float8 as open, coalesce(sum(v.won), 0)::float8 as won,
      count(*) filter (where b.is_sample)::int as samples, coalesce(sum(v.open) filter (where b.is_sample), 0)::float8 as sample_open, coalesce(sum(v.won) filter (where b.is_sample), 0)::float8 as sample_won from businesses b
      left join lateral (select sum(value) filter (where status = 'open') as open, sum(value) filter (where status = 'won') as won from deals d where d.business_id = b.id) v on true
      where ${where} group by b.stage`,
    sql`with c as (select b.id, b.name, b.city, b.district, b.state, b.opportunity_score, b.score_confidence, b.stage, b.stage_changed_at, b.board_position, b.assigned_to, b.tags, b.is_sample, b.do_not_contact, b.lost_reason,
          coalesce(v.open, 0)::float8 as open_value, coalesce(v.won, 0)::float8 as won_value, (select min(x.due_at) from follow_ups x where x.business_id = b.id and x.done_at is null) as next_follow_up
        from businesses b left join lateral (select sum(value) filter (where status = 'open') as open, sum(value) filter (where status = 'won') as won from deals d where d.business_id = b.id) v on true where ${where}),
      ranked as (select c.*, row_number() over (partition by c.stage order by ${order}) as rn from c)
      select * from ranked where rn > ${o.offset ?? 0} and rn <= ${(o.offset ?? 0) + Math.min(o.limit ?? 100, 200)} order by rn`
  ]);
  return wanted.map((stage) => {
    const t = totals.find((x) => x.stage === stage);
    return { stage, count: t?.n ?? 0, value: (stage === 'won' ? t?.won : t?.open) ?? 0, samples: t?.samples ?? 0, sample_value: (stage === 'won' ? t?.sample_won : t?.sample_open) ?? 0, items: cards.filter((x) => x.stage === stage).map(({ rn: _rn, ...x }) => x) as unknown as PipelineCard[] };
  });
}
