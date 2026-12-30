import { describe, expect, it } from 'vitest';
import { guardReport, inventedNumbers, rulesReport, unsafeClaim, buildEvidence } from '@/lib/analyst';
import type { EvidenceItem } from '@/lib/intel';
import { CHANNELS, composeDraft, hasOptOut, isSpoken, LANGUAGES, TONES } from '@/lib/messages';
import { outreachPolicy, type OutreachFacts } from '@/lib/outreach';
import { readSettings } from '@/lib/settings';
import type { Business } from '@/lib/types';

const business = {
  id: '1', name: 'Klinik Pergigian Sinar Sdn Bhd', industry: 'dental', address: '12 Jalan Sultan', city: 'Ipoh', state: 'MY-08', phone: '05-545 0286', email: null, whatsapp_url: null, socials: [], rating: null, review_count: null, opening_hours: null,
  website_url: null, website_status: 'unknown', website_checks: [], website_checked_at: null, recommended_services: ['website', 'booking'], do_not_contact: false, discovered_at: '2026-12-01T00:00:00Z', source_confidence: 0.9
} as unknown as Business;
const evidence = buildEvidence({ business, sources: [{ provider: 'overture', attribution: null, retrieved_at: '2026-12-01T00:00:00Z' }], analysis: null });

describe('business analyst', () => {
  it('never says there is no website when a source merely lists none', () => {
    const r = rulesReport({ business, evidence, scores: null, settings: readSettings({}), portfolio: [] });
    expect(evidence.map((e) => e.id)).toContain('no_website_listed');
    expect(evidence.map((e) => e.id)).not.toContain('no_website');
    expect(`${r.summary} ${r.presence}`).not.toMatch(/has no website|does not have a website/i);
    expect(r.observed.every((o) => o.evidence.length > 0)).toBe(true);
    expect([r.summary, r.presence, r.approach, ...r.assumptions, ...r.questions, ...r.opportunities.map((o) => o.why)].filter(unsafeClaim)).toEqual([]);
  });
  it.each(['You are losing RM5,000 every month', 'This costs you customers every day', 'We guarantee more bookings', 'Following up on our call last week', 'Anda kehilangan pelanggan', '您每天都在流失客户'])('rejects the claim: %s', (t) => expect(unsafeClaim(t)).toBe(true));
  it.each(['The page took 6 seconds to open.', 'Customers cannot book online.', 'How do customers book today?'])('allows the observation: %s', (t) => expect(unsafeClaim(t)).toBe(false));
  it('spots figures that no evidence contains', () => {
    expect(inventedNumbers('Rated 4.7 from 1,230 reviews, 87% on mobile', ['Rated 4.7 from 1230 reviews.'])).toEqual(['87']);
  });
  it('drops what a model made up and keeps the rules-based text instead', () => {
    const fallback = rulesReport({ business, evidence, scores: null, settings: readSettings({}), portfolio: [] });
    const bad = guardReport({ summary: 'They lose 40% of customers.', presence: 'Fine.', observed: [{ text: 'Has 900 reviews.', evidence: ['made_up'] }], assumptions: ['May take bookings by phone.'], opportunities: [{ title: 'x', why: 'y', evidence: [] }] as never, approach: 'We guarantee results.', questions: ['How do you book?'] }, evidence, fallback);
    expect(bad.summary).toBe(fallback.summary);
    expect(bad.observed).toEqual(fallback.observed);
    expect(bad.opportunities).toEqual(fallback.opportunities);
    expect(bad.approach).toBe(fallback.approach);
  });
});

describe('message drafts', () => {
  const all = LANGUAGES.flatMap((l) => TONES.flatMap((t) => CHANNELS.map((c) => ({ l: l.id, t: t.id, c: c.id }))));
  it(`all ${all.length} templates say who writes, offer a way out, and claim nothing we do not know`, () => {
    for (const { l, t, c } of all) {
      const d = composeDraft({ channel: c, language: l, tone: t, business, fromListing: true, sender: 'Kai', studio: 'KODE Studio', evidence, hasWebsite: false });
      const label = `${l}/${t}/${c}`;
      const text = `${d.subject ?? ''} ${d.body}`;
      expect(d.body.length, label).toBeGreaterThan(40);
      expect(unsafeClaim(text), label).toBe(false);
      expect(text, label).not.toMatch(/undefined|null|\{\w+\}|—|Sdn Bhd/);
      expect(d.evidence.every((e) => evidence.some((x) => x.id === e)), label).toBe(true);
      if (!isSpoken(c)) { expect(text, label).toContain('KODE Studio'); expect(hasOptOut(d.body), label).toBe(true); }
    }
  });
  it('mentions only facts it was given', () => {
    const e: EvidenceItem[] = [];
    const d = composeDraft({ channel: 'whatsapp', language: 'en', tone: 'friendly', business, fromListing: false, sender: 'Kai', studio: 'KODE Studio', evidence: e, hasWebsite: false });
    expect(d.evidence).toEqual([]);
    expect(d.body).not.toMatch(/website could not|no website/i);
  });
});

describe('contact limits', () => {
  const NOW = new Date('2026-12-30T00:00:00Z');
  const ok: OutreachFacts = { do_not_contact: false, dnc_reason: null, suppressed: null, is_sample: false, last_out_at: null, unanswered: 0 };
  const rules = { minDaysBetween: 7, maxUnanswered: 3 };
  it('allows a first contact', () => expect(outreachPolicy(ok, rules, NOW).allowed).toBe(true));
  it.each([['do not contact', { do_not_contact: true }], ['suppressed', { suppressed: 'phone' }], ['sample data', { is_sample: true }], ['too many unanswered', { unanswered: 3 }]])('blocks for good: %s', (_, o) => expect(outreachPolicy({ ...ok, ...o }, rules, NOW)).toMatchObject({ allowed: false, blocked: true }));
  it('makes you wait between contacts and names the date', () => {
    expect(outreachPolicy({ ...ok, last_out_at: '2026-12-27T00:00:00.000Z', unanswered: 1 }, rules, NOW)).toMatchObject({ allowed: false, blocked: false, next_at: '2027-01-03T00:00:00.000Z' });
    expect(outreachPolicy({ ...ok, last_out_at: '2026-12-20T00:00:00.000Z', unanswered: 1 }, rules, NOW).allowed).toBe(true);
  });
});
