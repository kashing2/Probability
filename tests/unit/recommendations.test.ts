import { describe, expect, it } from 'vitest';
import { recommend, type RecLead } from '@/lib/recommendations';
import { matchPortfolio } from '@/lib/portfolio';
import { fromInput, klDay, monthGrid, relativeDay, toInput } from '@/lib/dates';

const now = new Date('2026-12-30T04:00:00Z'); // noon in Kuala Lumpur
const day = (n: number) => new Date(now.getTime() - n * 864e5).toISOString();
const rules = { minDaysBetween: 7, maxUnanswered: 3 };
const lead = (o: Partial<RecLead>): RecLead => ({
  id: 'a', name: 'Kedai A', stage: 'contacted', stage_changed_at: day(10), opportunity_score: 60, do_not_contact: false, is_sample: false, channels: ['phone'],
  last_out: null, last_in: null, unanswered: 0, first_unanswered_at: null, next_follow_up: null, ...o
});
const one = (o: Partial<RecLead>) => recommend([lead(o)], rules, now)[0];
const out = (n: number) => ({ at: day(n), type: 'whatsapp' });

describe('recommendations', () => {
  it('never suggests a do-not-contact, won or lost lead', () => {
    const base = { last_out: out(20), unanswered: 1, first_unanswered_at: day(20) };
    expect(recommend([lead({ ...base, do_not_contact: true }), lead({ ...base, stage: 'dnc' }), lead({ ...base, stage: 'won' }), lead({ ...base, stage: 'lost' })], rules, now)).toEqual([]);
  });
  it('waits for the minimum number of days before a second attempt', () => {
    expect(one({ last_out: out(6), unanswered: 1, first_unanswered_at: day(6) })).toBeUndefined();
    const r = one({ last_out: out(8), unanswered: 1, first_unanswered_at: day(8) })!;
    expect(r.rule).toBe('no_reply');
    expect(r.reason).toBe('Last contacted by WhatsApp on 22 Dec 2026, 8 days ago. No reply logged. 1 of 3 attempts used.');
  });
  it('suggests stopping, not writing again, at the attempt limit', () => {
    const r = one({ last_out: out(8), unanswered: 3, first_unanswered_at: day(30) })!;
    expect(r).toMatchObject({ rule: 'limit_reached', move_to: 'later' });
    expect(r.follow_up).toBeUndefined();
  });
  it('follows up a silent proposal after five days, but not when they replied or a step is planned', () => {
    const p = { stage: 'proposal' as const, stage_changed_at: day(6) };
    expect(one(p)?.rule).toBe('proposal_silent');
    expect(one({ ...p, stage_changed_at: day(4) })).toBeUndefined();
    expect(one({ ...p, last_out: out(6), last_in: { at: day(2), type: 'email' } })?.rule).toBe('reply_waiting');
    expect(one({ ...p, next_follow_up: { id: 'f', at: day(-3), kind: 'call', title: 'Call' } })).toBeUndefined();
  });
  it('covers idle interest, tomorrow’s meeting and leads set aside', () => {
    expect(one({ stage: 'interested', stage_changed_at: day(3) })?.rule).toBe('no_next_step');
    expect(one({ stage: 'meeting', next_follow_up: { id: 'f', at: '2026-12-31T02:00:00Z', kind: 'meeting', title: 'Site visit' } })).toMatchObject({ rule: 'meeting_tomorrow', reason: 'Meeting tomorrow, 31 Dec, 10:00 am: Site visit.' });
    expect(one({ stage: 'later', next_follow_up: { id: 'f', at: day(0), kind: 'task', title: 'x' } })?.rule).toBe('later_due');
    expect(one({ stage: 'later', stage_changed_at: day(31) })?.rule).toBe('later_undated');
  });
  it('suggests first contact only for strong leads that publish a channel', () => {
    expect(one({ stage: 'discovered', opportunity_score: 82 })?.reason).toContain('Scores 82 of 100');
    expect(one({ stage: 'discovered', opportunity_score: 82, channels: [] })).toBeUndefined();
    expect(one({ stage: 'discovered', opportunity_score: 60 })).toBeUndefined();
    expect(recommend(Array.from({ length: 9 }, (_, i) => lead({ id: `${i}`, stage: 'qualified', opportunity_score: 90 })), rules, now)).toHaveLength(5);
  });
  it('treats an answered call as an answer', () => {
    expect(one({ last_out: { at: day(3), type: 'call' }, last_in: { at: day(3), type: 'call' }, unanswered: 0 })).toBeUndefined();
    expect(one({ last_out: { at: day(8), type: 'call' }, last_in: { at: day(8), type: 'call' }, unanswered: 0 })?.rule).toBe('no_next_step');
  });
});

describe('portfolio matching', () => {
  const p = (o: object) => ({ id: 'x', industries: [] as string[], services: ['website'] as string[], permission: 'granted' as const, position: 0, ...o });
  it('leaves out declined projects and flags unconfirmed ones', () => {
    const r = matchPortfolio([p({ id: 'no', permission: 'declined', industries: ['dental'] }), p({ id: 'ask', permission: 'unconfirmed', industries: ['dental'] }), p({ id: 'yes' }), p({ id: 'other', services: ['app'] })] as never[], 'dental', ['website']);
    expect(r.map((m) => [(m.project as { id: string }).id, m.needs_permission])).toEqual([['ask', true], ['yes', false]]);
    expect(r[0]!.reason).toContain('same trade');
  });
});

describe('Kuala Lumpur dates', () => {
  it('uses the local calendar day, not UTC', () => {
    expect(klDay('2026-12-30T17:00:00Z')).toBe('2026-12-31');
    expect(fromInput('2026-12-31T09:30')).toBe('2026-12-31T01:30:00.000Z');
    expect(toInput('2026-12-31T01:30:00Z')).toBe('2026-12-31T09:30');
    expect(relativeDay('2026-12-30T17:00:00Z', now)).toBe('Tomorrow');
    expect(monthGrid('2026-12-15')[0]).toBe('2026-11-30');
  });
});
