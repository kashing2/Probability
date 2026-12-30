import { describe, expect, it } from 'vitest';
import type { AnalysisScores, Finding, FindingId } from '@/lib/intel';
import { recommendServices, scoreBusiness, type ScoreInput } from '@/lib/scoring';
import { readSettings } from '@/lib/settings';

const S = readSettings({});
const NOW = new Date('2026-12-30T00:00:00Z');
const base: ScoreInput = { industry: 'dental', state: 'MY-10', website_url: null, website_status: 'unknown', socials: 1, phone: '03-1234 5678', email: null, whatsapp_url: null, review_count: null, source_confidence: 0.9, source_updated_at: '2026-12-01T00:00:00Z', verified_at: null, analysis: null };
const score = (o: Partial<ScoreInput>, s = S) => scoreBusiness({ ...base, ...o }, s, NOW);
const factor = (o: Partial<ScoreInput>, id: string) => score(o).factors.find((f) => f.id === id)!;
const scores = (n: number): AnalysisScores => ({ mobile: n, performance: n, design: n, accessibility: n, seo: n, conversion: n, overall: n });
const site = (n: number, findings: [FindingId, Finding['status'], string][] = []): Partial<ScoreInput> => ({
  website_url: 'https://x.my', website_status: 'verified', analysis: { scores: scores(n), findings: findings.map(([id, status, detail]) => ({ id, status, detail, area: 'conversion', title: id })), finished_at: '2026-12-29T00:00:00Z' }
});

describe('opportunity score', () => {
  it('adds up: the points of the factors make the score', () => {
    for (const o of [{}, { website_status: 'not_found' as const }, site(40), site(95)]) {
      const r = score(o);
      expect(Math.abs(r.factors.reduce((s, f) => s + f.points, 0) - r.score)).toBeLessThan(1);
      expect(r.score).toBeGreaterThanOrEqual(0);
      expect(r.score).toBeLessThanOrEqual(100);
    }
  });
  it('trusts a search more than a listing that shows no website', () => {
    const [listed, searched] = [score({}), score({ website_status: 'not_found' })];
    expect(searched.score).toBeGreaterThan(listed.score);
    expect(searched.confidence).toBeGreaterThan(listed.confidence);
    expect(factor({}, 'missing_website').reason).toMatch(/not yet confirmed/i);
  });
  it('does not rate a weak and a strong website the same', () => {
    expect(score(site(35)).score).toBeGreaterThan(score(site(92)).score + 25);
  });
  it('treats a parked address as having no website, and says why', () => {
    const o = { website_url: 'https://x.my', website_status: 'unavailable' as const, parked: 'The page is a parking page from a domain company.' };
    expect(factor(o, 'missing_website')).toMatchObject({ applicable: true });
    expect(factor(o, 'missing_website').reason).toContain('parking page');
    expect(score(o).score).toBeGreaterThan(score({ ...o, parked: null }).score);
    expect(recommendServices({ ...base, ...o })).toContain('website');
  });
  it('says so when a check ran but could not tell', () => {
    expect(factor(site(60, [['booking', 'unknown', 'Unclear.']]), 'booking')).toMatchObject({ value: null, reason: expect.stringMatching(/could not tell/) });
    expect(factor({ website_url: 'https://x.my' }, 'booking').reason).toMatch(/not analysed/);
  });
  it('gives little confidence to a business we know little about', () => {
    expect(score({ industry: null, phone: null, socials: 0, source_confidence: null, source_updated_at: null, website_url: 'https://x.my' }).confidence).toBeLessThan(40);
  });
  it('follows the weights', () => {
    const only = readSettings({ weights: Object.fromEntries(Object.keys(S.weights).map((k) => [k, k === 'missing_website' ? 50 : 0])) });
    expect(score({ website_status: 'not_found' }, only).score).toBe(100);
  });
});
