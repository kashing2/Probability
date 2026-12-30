import type { AnalysisScores, Finding, FindingId } from '@/lib/intel';
import type { Expectations, SiteMetrics } from './types';

/**
 * How website scores are made. Every number is 0 to 100 and follows from the findings and measurements alone, so the
 * same page state always gets the same score.
 *
 * - A finding earns its weight times 1 (pass), 0.5 (warn) or 0 (fail). "info" and "unknown" are left out of the total.
 * - An area is scored only when at least half of its weight was measured. Otherwise it is null, not zero.
 * - Performance uses the measured values on a sliding scale instead of pass and fail.
 * - Accessibility starts at 100 and loses points per broken axe-core rule.
 */
const WEIGHTS: Record<'mobile' | 'design' | 'seo' | 'conversion', Partial<Record<FindingId, number>>> = {
  mobile: { viewport_meta: 40, mobile_overflow: 25, tap_targets: 15, text_size: 20 },
  // There is no way to measure taste. These are signs of age and disorder only.
  design: { legacy_tech: 35, copyright_year: 20, viewport_meta: 20, navigation: 10, font_count: 10, layout_shift: 5 },
  seo: { title: 25, meta_description: 20, h1: 15, og_tags: 10, lang: 10, structured_data: 10, https: 10 },
  conversion: { cta_clear: 25, phone_visible: 20, contact_form: 20, whatsapp_link: 15, email_visible: 5, booking: 20, online_store: 20 }
};
const OVERALL: Record<Exclude<keyof AnalysisScores, 'overall'>, number> = { mobile: 20, performance: 20, conversion: 20, design: 15, seo: 15, accessibility: 10 };

const VALUE = { pass: 1, warn: 0.5, fail: 0 } as const;
const slide = (v: number, best: number, worst: number) => Math.max(0, Math.min(1, (worst - v) / (worst - best)));

function weighted(parts: [weight: number, value: number | null][]): number | null {
  const total = parts.reduce((s, [w]) => s + w, 0);
  const known = parts.filter((p): p is [number, number] => p[1] !== null);
  const seen = known.reduce((s, [w]) => s + w, 0);
  return !total || seen < total / 2 ? null : Math.round((known.reduce((s, [w, v]) => s + w * v, 0) / seen) * 100);
}

export function computeScores(findings: Finding[], m: Pick<SiteMetrics, 'lcp' | 'fcp' | 'load' | 'cls' | 'bytes' | 'axe' | 'mobile'>, expects: Expectations): AnalysisScores {
  const status = (id: FindingId) => findings.find((f) => f.id === id)?.status;
  const area = (name: keyof typeof WEIGHTS) =>
    weighted(
      (Object.entries(WEIGHTS[name]) as [FindingId, number][])
        // Booking and a store count only for trades that need them, or when the site has them anyway.
        .filter(([id]) => (id !== 'booking' || expects.booking || status(id) === 'pass') && (id !== 'online_store' || expects.store || status(id) === 'pass'))
        // A neutral fact is no evidence either way and does not make the area "unmeasured".
        .filter(([id]) => status(id) !== 'info')
        .map(([id, w]) => [w, (VALUE as Record<string, number>)[status(id) ?? ''] ?? null])
    );

  const main = m.lcp ?? m.fcp ?? m.load;
  const phone = m.mobile ? (m.mobile.lcp ?? m.mobile.fcp ?? m.mobile.load) : null;
  const s: AnalysisScores = {
    mobile: area('mobile'),
    performance: weighted([
      [35, main === null ? null : slide(main, 1500, 6000)],
      [15, phone === null ? null : slide(phone, 1500, 6000)],
      [15, m.load === null ? null : slide(m.load, 2500, 12_000)],
      [20, m.bytes ? slide(m.bytes, 1e6, 8e6) : null],
      [15, m.cls === null ? null : slide(m.cls, 0.05, 0.4)]
    ]),
    design: area('design'),
    accessibility: m.axe ? Math.max(0, 100 - m.axe.critical * 20 - m.axe.serious * 12 - m.axe.moderate * 4 - m.axe.minor * 2) : null,
    seo: area('seo'),
    conversion: area('conversion'),
    overall: null
  };
  // A desktop page shrunk onto a phone is unusable there, however large its text and buttons are.
  if (s.mobile !== null && status('viewport_meta') === 'fail') s.mobile = Math.min(s.mobile, 30);
  s.overall = weighted((Object.entries(OVERALL) as [keyof typeof OVERALL, number][]).map(([k, w]) => [w, s[k] === null ? null : s[k]! / 100]));
  return s;
}

/**
 * Digital maturity, 0 to 100: how much of a working online presence the business already has.
 * 25 a working website, 35 its overall quality, 15 a direct way to enquire, 15 booking or online ordering where the
 * trade needs it, 5 a second language, 5 linked social profiles.
 */
export function digitalMaturity(findings: Finding[], scores: AnalysisScores, socials: number, languages: number, expects: Expectations): number {
  const ok = (id: FindingId) => findings.find((f) => f.id === id)?.status === 'pass';
  const sells = ok('booking') || ok('online_store');
  const parts: [number, number | null][] = [
    [25, 1],
    [35, scores.overall === null ? null : scores.overall / 100],
    [15, [ok('phone_visible'), ok('whatsapp_link'), ok('contact_form')].filter(Boolean).length / 3],
    ...(expects.booking || expects.store || sells ? [[15, sells ? 1 : 0] as [number, number]] : []),
    [5, languages > 1 ? 1 : 0],
    [5, socials ? 1 : 0]
  ];
  return weighted(parts) ?? 25;
}
