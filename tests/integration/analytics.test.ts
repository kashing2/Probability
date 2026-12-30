import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { StageId } from '@/lib/stages';
import { analytics, analyticsQuery, monthsBetween } from '@/server/analytics';
import { createBusiness } from '@/server/businesses';
import { closeDb, withOrg, type Scope } from '@/server/db';
import { makeOrg } from './helpers';

afterAll(closeDb);
const kl = (d: string, t = '12:00') => new Date(`${d}T${t}:00+08:00`);
const run = (o: Scope, q: object = {}) => withOrg(o, (sql) => analytics(sql, o, analyticsQuery.parse(q)));

interface Seed {
  name: string; at: Date; state?: string; industry?: string; sample?: boolean; score?: number; site?: string; verified?: boolean; person?: string; provider?: string; services?: string[];
  moves?: [StageId, StageId, Date][]; stage?: StageId; acts?: { type: string; direction?: string; outcome?: string }[]; deals?: { value: number; status: string; closed?: Date; service?: string }[]; done?: string | null;
}
const seed = (o: Scope, b: Seed) =>
  withOrg(o, async (sql) => {
    const { id } = await createBusiness(sql, o, { name: b.name, state: b.state, industry: b.industry, is_sample: b.sample }, { provider: b.provider ?? 'manual' });
    await sql`update businesses set discovered_at = ${b.at}, opportunity_score = ${b.score ?? null}, website_status = ${b.site ?? 'unknown'}, verified_at = ${b.verified ? b.at : null}, stage = ${b.stage ?? b.moves?.at(-1)?.[1] ?? 'discovered'}, assigned_to = ${b.person ?? null},
      recommended_services = ${b.services ?? []}, stage_changed_at = ${b.at} where id = ${id}`;
    for (const [from, to, at] of b.moves ?? []) await sql`insert into activities (org_id, business_id, type, meta, at) values (${o.orgId}, ${id}, 'stage', ${sql.json({ from, to })}, ${at})`;
    for (const a of b.acts ?? []) await sql`insert into activities (org_id, business_id, type, direction, outcome, at) values (${o.orgId}, ${id}, ${a.type}, ${a.direction ?? null}, ${a.outcome ?? null}, ${b.at})`;
    for (const d of b.deals ?? []) await sql`insert into deals (org_id, business_id, title, value, status, closed_at, service) values (${o.orgId}, ${id}, 'Deal', ${d.value}, ${d.status}, ${d.closed ?? null}, ${d.service ?? null})`;
    if (b.done !== undefined) await sql`insert into follow_ups (org_id, business_id, title, due_at, done_at, outcome) values (${o.orgId}, ${id}, 'Call', ${b.at}, ${b.at}, ${b.done})`;
    return id;
  });

describe('analytics on a small known data set', () => {
  let o: Scope & { userId: string };
  const nov = { from: '2026-11-01', to: '2026-11-30' };
  beforeAll(async () => {
    o = await makeOrg('owner', { acquisitionCostPerMonth: 600 });
    // Won through every stage: 10 days, RM 5,000.
    await seed(o, { name: 'Klinik A', at: kl('2026-11-02'), state: 'MY-08', industry: 'dental', score: 90, site: 'not_found', verified: true, moves: [['discovered', 'contacted', kl('2026-11-03')], ['contacted', 'proposal', kl('2026-11-05')], ['proposal', 'won', kl('2026-11-12')]], deals: [{ value: 5000, status: 'won', closed: kl('2026-11-12'), service: 'website' }], done: 'They replied', person: o.userId });
    // Discovered in October, won in November: money of November, not a lead of November. 30 days, RM 3,000.
    await seed(o, { name: 'Restoran B', at: kl('2026-10-10'), state: 'MY-08', industry: 'restaurant', moves: [['discovered', 'won', kl('2026-11-09')]], deals: [{ value: 3000, status: 'won', closed: kl('2026-11-09'), service: 'booking' }] });
    // Lost after a proposal, with a deal that must not count anywhere.
    await seed(o, { name: 'Kafe C', at: kl('2026-11-04'), state: 'MY-07', industry: 'cafe', score: 70, site: 'verified', moves: [['discovered', 'proposal', kl('2026-11-06')], ['proposal', 'lost', kl('2026-11-20')]], deals: [{ value: 9999, status: 'lost', closed: kl('2026-11-20') }] });
    // Contact and reply only on the timeline, the stage was never moved. A cancelled follow-up is not a completed one.
    await seed(o, { name: 'Salon D', at: kl('2026-11-05'), state: 'MY-07', industry: 'beauty', score: 50, acts: [{ type: 'call', direction: 'out', outcome: 'Spoke to them' }], deals: [{ value: 2000, status: 'open', service: 'website' }], done: 'Cancelled: do not contact' });
    // Dropped on Won by mistake and moved back.
    await seed(o, { name: 'Bengkel E', at: kl('2026-11-06'), state: 'MY-08', industry: 'dental', verified: true, services: ['app'], moves: [['discovered', 'won', kl('2026-11-07')], ['won', 'qualified', kl('2026-11-07', '12:01')]] });
    await seed(o, { name: 'Contoh F', at: kl('2026-11-06'), sample: true, score: 95, moves: [['discovered', 'won', kl('2026-11-07')]], deals: [{ value: 77777, status: 'won', closed: kl('2026-11-07') }] });
    const other = await makeOrg();
    await seed(other, { name: 'Orang Lain', at: kl('2026-11-06'), moves: [['discovered', 'won', kl('2026-11-07')]], deals: [{ value: 11111, status: 'won', closed: kl('2026-11-07') }, { value: 1, status: 'open' }] });
    await withOrg(o, (sql) => sql`insert into usage_events (org_id, provider, operation, cost_usd, at) values (${o.orgId}, 'x', 'y', 1.25, ${kl('2026-11-10')}), (${o.orgId}, 'x', 'y', 5, ${kl('2026-12-01')})`);
  });

  it('counts leads and rates over the leads discovered in the period', async () => {
    const { leads: l, samples } = await run(o, nov);
    expect(l).toMatchObject({ discovered: 4, verified: 2, qualified: 4 });
    expect(Object.fromEntries(l.funnel.map((s) => [s.stage, s.n]))).toEqual({ discovered: 4, qualified: 4, review: 4, contacted: 4, replied: 4, interested: 3, meeting: 3, proposal: 3, negotiation: 2, won: 1 });
    expect(l.contact).toEqual({ n: 4, of: 4, value: 1 });
    expect(l.proposal).toEqual({ n: 1, of: 3, value: 1 / 3 });
    expect(l.closing).toEqual({ n: 1, of: 2, value: 0.5 });
    expect(Object.fromEntries(l.website.map((w) => [w.id, w.n]))).toEqual({ verified: 1, not_found: 1, unavailable: 0, inaccessible: 0, unknown: 2 });
    expect(Object.fromEntries(l.bands.map((b) => [b.id, b.n]))).toEqual({ high: 1, strong: 1, review: 1, low: 0, limited: 0, none: 1 });
    expect(l.industries.find((i) => i.id === 'dental')).toEqual({ id: 'dental', leads: 2, contacted: 2, won: 1, revenue: 5000 });
    expect(l.states.map((s) => [s.id, s.leads, s.won, s.revenue])).toEqual([['MY-08', 2, 1, 5000], ['MY-07', 2, 0, 0]]);
    expect(l.followUps.with).toEqual({ leads: 1, reply: { n: 1, of: 1, value: 1 }, won: { n: 1, of: 1, value: 1 } });
    expect(l.followUps.without).toMatchObject({ leads: 3, won: { n: 0, of: 3, value: 0 } });
    expect(samples).toEqual({ included: false, excluded: 1 });
  });
  it('keeps revenue of the period apart from open deals', async () => {
    const { money: m } = await run(o, nov);
    expect(m).toMatchObject({ revenue: 8000, deals: 2, averageDeal: 4000, won: 2, open: { value: 2000, deals: 1 }, meteredUsd: 1.25 });
    expect(m.open.stages).toEqual([{ stage: 'discovered', value: 2000, deals: 1 }]);
    expect(m.cycle.n).toBe(2);
    expect(m.cycle.median).toBeCloseTo(20, 5);
    expect(m.cost).toEqual({ reason: null, total: 600, perLead: 150, perWon: 300 });
    expect(m.services).toEqual([{ id: 'website', revenue: 5000, won: 1, open: 2000 }, { id: 'booking', revenue: 3000, won: 1, open: 0 }]);
  });
  it('adds up over time to the same totals', async () => {
    for (const q of [nov, { from: '2026-09-01', to: '2026-12-15' }, { from: '2025-12-01', to: '2026-12-15' }]) {
      const r = await run(o, q), sum = (k: 'discovered' | 'won' | 'revenue') => r.series.points.reduce((s, p) => s + p[k], 0);
      expect([sum('discovered'), sum('won'), sum('revenue')], r.series.unit).toEqual([r.leads.discovered, r.money.won, r.money.revenue]);
    }
    expect((await run(o, nov)).series.points).toHaveLength(30);
  });
  it('shows samples only when asked', async () => {
    const r = await run(o, { ...nov, samples: 'true' });
    expect(r.leads.discovered).toBe(5);
    expect(r.money.revenue).toBe(85777);
    expect(r.samples).toEqual({ included: true, excluded: 0 });
  });
  it('filters by state, industry, salesperson, source and service, and then gives no cost', async () => {
    const count = async (q: object) => { const r = await run(o, { ...nov, ...q }); return [r.leads.discovered, r.money.revenue, r.money.open.value]; };
    expect(await count({ state: 'MY-08' })).toEqual([2, 8000, 0]);
    expect(await count({ industry: 'beauty' })).toEqual([1, 0, 2000]);
    expect(await count({ person: o.userId })).toEqual([1, 5000, 0]);
    expect(await count({ person: 'none' })).toEqual([3, 3000, 2000]);
    expect(await count({ source: 'csv' })).toEqual([0, 0, 0]);
    expect(await count({ service: 'website' })).toEqual([2, 5000, 2000]);
    expect(await count({ service: 'app' })).toEqual([1, 0, 0]);
    expect((await run(o, { ...nov, state: 'MY-08' })).money).toMatchObject({ cost: { reason: 'filtered' }, meteredUsd: null });
  });
  it('covers everything when no dates are given', async () => {
    const r = await run(o, { to: '2026-12-15' });
    expect(r.period.from).toBe('2026-10-10');
    expect(r.leads.discovered).toBe(5);
  });
});

describe('analytics at the edges', () => {
  it('has no rate, average or cost where there is nothing to divide by', async () => {
    const o = await makeOrg();
    const r = await run(o);
    expect(r.period.from).toBeNull();
    expect([r.leads.contact, r.leads.reply, r.leads.closing].map((x) => x.value)).toEqual([null, null, null]);
    expect(r.money).toMatchObject({ revenue: 0, averageDeal: null, cycle: { median: null, n: 0 }, cost: { reason: 'not_configured' } });
    await seed(o, { name: 'Baru', at: kl('2026-11-06') });
    const one = await run(o, { from: '2026-11-01', to: '2026-11-30' });
    expect(one.leads.contact).toEqual({ n: 0, of: 1, value: 0 });
    expect(one.leads.reply.value).toBeNull();
  });
  it('starts a day at midnight in Kuala Lumpur, not in UTC', async () => {
    const o = await makeOrg();
    await seed(o, { name: 'Sebelum', at: new Date('2026-11-09T15:59:59Z') }); // 23:59:59 on the 9th
    await seed(o, { name: 'Selepas', at: new Date('2026-11-09T16:00:00Z') }); // 00:00 on the 10th
    const day = async (d: string) => (await run(o, { from: d, to: d })).leads.discovered;
    expect([await day('2026-11-09'), await day('2026-11-10')]).toEqual([1, 1]);
    expect((await run(o, { from: '2026-11-09', to: '2026-11-10' })).series.points.map((p) => [p.start, p.discovered])).toEqual([['2026-11-09', 1], ['2026-11-10', 1]]);
  });
  it('refuses dates that do not exist or run backwards', () => {
    expect(analyticsQuery.safeParse({ from: '2026-02-30' }).success).toBe(false);
    expect(analyticsQuery.safeParse({ from: '2026-03-02', to: '2026-03-01' }).success).toBe(false);
  });
  it('shares a monthly cost by day', () => {
    expect(monthsBetween('2026-02-01', '2026-02-28')).toBe(1);
    expect(monthsBetween('2026-01-01', '2026-12-31')).toBeCloseTo(12, 10);
    expect(monthsBetween('2026-04-16', '2026-05-31')).toBe(1.5);
  });
});
