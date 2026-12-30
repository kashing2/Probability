import type { AnalysisScores, Finding, FindingId, ScoreBreakdown, ScoreFactor } from './intel';
import { SERVICE_LABEL } from './catalogue';
import { FACTOR_DEFS, type FactorId, type OrgSettings } from './settings';
import type { WebsiteStatus } from './stages';
import { industryById, type ServiceId } from './taxonomy';

export const SCORE_VERSION = 1;

export interface ScoreInput {
  industry: string | null;
  state: string | null;
  website_url: string | null;
  website_status: WebsiteStatus;
  /** True when the business's only published web presence is a social profile. */
  socials: number;
  phone: string | null;
  email: string | null;
  whatsapp_url: string | null;
  review_count: number | null;
  source_confidence: number | null;
  /** Latest date any source reported the record, ISO. */
  source_updated_at: string | null;
  verified_at: string | null;
  analysis: { scores: AnalysisScores; findings: Finding[]; finished_at: string | null } | null;
  /** Set when the latest check found a parking or suspension page: an address, but no website. */
  parked?: string | null;
}

/** A parked or suspended address does not count. A listed address nobody has checked yet does. */
const hasWebsite = (b: Pick<ScoreInput, 'website_status' | 'website_url' | 'parked'>) => !b.parked && (b.website_status === 'verified' || (!!b.website_url && b.website_status !== 'not_found'));
const clamp = (n: number) => Math.max(0, Math.min(1, n));
const round2 = (n: number) => Math.round(n * 100) / 100;

/**
 * Transparent weighted score. Each factor is worth its weight times a 0-1 value; the score is the share of the
 * applicable weight that was earned. Missing evidence earns nothing and lowers confidence, so a business we know
 * little about cannot rank high. The score orders leads. It is not a probability that they will buy.
 */
export function scoreBusiness(b: ScoreInput, settings: Pick<OrgSettings, 'weights' | 'territory'>, now = new Date()): ScoreBreakdown {
  const ind = b.industry ? industryById.get(b.industry) : undefined;
  const a = b.analysis;
  const finding = (id: FindingId) => a?.findings.find((f) => f.id === id);
  const bad = (id: FindingId) => {
    const f = finding(id);
    return !f || f.status === 'unknown' ? null : f.status === 'fail' ? 1 : f.status === 'warn' ? 0.5 : 0;
  };
  const days = (iso: string | null) => (iso ? (now.getTime() - new Date(iso).getTime()) / 864e5 : null);

  const hasSite = hasWebsite(b);
  const gap = (s: number | null | undefined) => (s === null || s === undefined ? null : clamp((85 - s) / 55));

  const out: Record<FactorId, { value: number | null; reason: string; applicable?: boolean }> = {
    missing_website: hasSite
      ? { value: 0, reason: 'The business has a website.', applicable: false }
      : b.parked ? { value: 0.9, reason: `There is an address but no website behind it. ${b.parked}` } : b.website_status === 'not_found'
        ? { value: 1, reason: 'A search found no website.' }
        : { value: 0.6, reason: 'Our sources list no website. Not yet confirmed by a search.' },
    mobile: !hasSite
      ? { value: null, reason: 'No website to test.', applicable: false }
      : { value: gap(a?.scores.mobile), reason: a?.scores.mobile == null ? 'Website not analysed yet.' : `Mobile score ${a.scores.mobile} of 100.` },
    outdated: (() => {
      if (!hasSite) return { value: null, reason: 'No website to test.', applicable: false };
      if (!a) return { value: null, reason: 'Website not analysed yet.' };
      const parts = [bad('copyright_year'), bad('legacy_tech'), gap(a.scores.design)].filter((x): x is number => x !== null);
      if (!parts.length) return { value: null, reason: 'Not enough was measured to judge.' };
      const notes = [finding('copyright_year'), finding('legacy_tech')].filter((f) => f && (f.status === 'fail' || f.status === 'warn')).map((f) => f!.detail);
      if (a.scores.design !== null) notes.push(`Design score ${a.scores.design} of 100.`);
      return { value: clamp(Math.max(...parts) * 0.7 + (parts.reduce((x, y) => x + y, 0) / parts.length) * 0.3), reason: notes.join(' ') || 'No signs of age found.' };
    })(),
    conversion: !hasSite
      ? { value: null, reason: 'No website to test.', applicable: false }
      : { value: gap(a?.scores.conversion), reason: a?.scores.conversion == null ? 'Website not analysed yet.' : `Enquiry flow score ${a.scores.conversion} of 100.` },
    booking: (() => {
      if (!ind || (!ind.booking && !ind.retail)) return { value: null, reason: ind ? 'This trade does not usually take bookings or online orders.' : 'Industry unknown.', applicable: !ind };
      const what = ind.booking ? 'booking' : 'online ordering';
      if (!hasSite)
        return b.website_status === 'not_found' ? { value: 1, reason: `No website, so no ${what} of its own.` } : { value: 0.5, reason: `No website listed, so probably no ${what} of its own.` };
      const f = finding(ind.booking ? 'booking' : 'online_store');
      if (!f || f.status === 'unknown') return { value: null, reason: a ? `The check could not tell whether the website offers ${what}.` : 'Website not analysed yet.' };
      return f.status === 'pass' ? { value: 0, reason: f.detail } : { value: 1, reason: f.detail };
    })(),
    active: (() => {
      const age = days(b.source_updated_at);
      const signals: [boolean, number, string][] = [
        [b.socials > 0, 0.3, 'has a public social profile'],
        [!!b.phone, 0.2, 'publishes a phone number'],
        [age !== null && age < 120, 0.25, 'was updated by its source in the last 4 months'],
        [(b.review_count ?? 0) >= 10, 0.25, `has ${b.review_count} reviews`],
        [(b.source_confidence ?? 0) >= 0.75, 0.25, 'is rated as reliably existing by the data source']
      ];
      const hit = signals.filter((s) => s[0]);
      return hit.length ? { value: clamp(hit.reduce((x, s) => x + s[1], 0)), reason: `The business ${hit.map((s) => s[2]).join(', ')}.` } : { value: null, reason: 'No signs of current activity on record.' };
    })(),
    fit: ind
      ? { value: ind.booking || ind.retail ? 1 : 0.8, reason: `${ind.label.en}: we can offer ${ind.services.slice(0, 3).map((x) => SERVICE_LABEL[x].en).join(', ')}.` }
      : { value: null, reason: 'Industry unknown, so fit cannot be judged.' },
    contact: (() => {
      const have = [b.phone && 'phone', b.email && 'email', b.whatsapp_url && 'WhatsApp link'].filter(Boolean);
      if (have.length) return { value: have.length >= 2 ? 1 : 0.75, reason: `Published: ${have.join(', ')}.` };
      return b.socials ? { value: 0.4, reason: 'Only reachable through a social profile.' } : { value: 0, reason: 'No published contact channel.' };
    })(),
    geo: !settings.territory.length
      ? { value: null, reason: 'No territory set in Settings.', applicable: false }
      : !b.state
        ? { value: null, reason: 'Location unknown.' }
        : settings.territory.includes(b.state) ? { value: 1, reason: 'Inside your territory.' } : { value: 0, reason: 'Outside your territory.' },
    freshness: (() => {
      const dates = [b.verified_at, a?.finished_at ?? null, b.source_updated_at].map(days).filter((d): d is number => d !== null);
      if (!dates.length) return { value: null, reason: 'No dated evidence.' };
      const d = Math.max(0, Math.min(...dates));
      return { value: clamp(1 - (d - 30) / 330), reason: `Newest evidence is ${Math.round(d)} day${Math.round(d) === 1 ? '' : 's'} old.` };
    })()
  };

  const factors: ScoreFactor[] = FACTOR_DEFS.map((d) => {
    const o = out[d.id];
    return { id: d.id, label: d.label, weight: settings.weights[d.id], value: o.value === null ? null : round2(o.value), points: 0, reason: o.reason, applicable: o.applicable ?? true };
  });
  const active = factors.filter((f) => f.applicable && f.weight > 0);
  const total = active.reduce((s, f) => s + f.weight, 0) || 1;
  for (const f of active) f.points = Math.round(((f.weight * (f.value ?? 0)) / total) * 1000) / 10;
  const score = Math.round(active.reduce((s, f) => s + (f.weight * (f.value ?? 0)) / total, 0) * 100);

  // Confidence: how much of the applicable weight rests on evidence, reduced when the key facts are unconfirmed.
  const known = active.reduce((s, f) => s + (f.value === null ? 0 : f.weight), 0) / total;
  const siteCertainty = b.parked || b.website_status === 'verified' || b.website_status === 'not_found' ? 1 : 0.6;
  const source = b.source_confidence ?? (b.verified_at ? 0.9 : 0.6);
  const confidence = Math.round(100 * clamp(known * 0.6 + known * siteCertainty * 0.25 + clamp(source) * 0.15));
  return { score, confidence, factors, version: SCORE_VERSION };
}

/** Services worth proposing, most relevant first. */
export function recommendServices(b: Pick<ScoreInput, 'industry' | 'website_status' | 'website_url' | 'analysis' | 'parked'>): ServiceId[] {
  const ind = b.industry ? industryById.get(b.industry) : undefined;
  const hasSite = hasWebsite(b);
  const out = new Set<ServiceId>();
  const s = b.analysis?.scores;
  const f = (id: FindingId) => b.analysis?.findings.find((x) => x.id === id)?.status;
  if (!hasSite) out.add('website');
  else if (s && ((s.mobile ?? 100) < 60 || (s.design ?? 100) < 55 || (s.overall ?? 100) < 55)) out.add('website');
  else if (s && (s.design ?? 100) < 75) out.add('design');
  if (ind?.booking && f('booking') !== 'pass') out.add('booking');
  if (ind?.retail && f('online_store') !== 'pass') out.add('ecommerce');
  for (const x of ind?.services ?? []) if (out.size < 4 && !(hasSite && x === 'website')) out.add(x);
  return [...out].slice(0, 4);
}
