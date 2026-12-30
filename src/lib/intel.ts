import type { ServiceId } from './taxonomy';

/** The shapes shared by the website analyser, the scoring engine, the analyst and the interface. */
export const AREAS = ['availability', 'mobile', 'performance', 'design', 'accessibility', 'seo', 'conversion', 'content'] as const;
export type Area = (typeof AREAS)[number];

/** Stable ids. Scoring, the analyst and message drafts look findings up by id, so renaming one is a breaking change. */
export const FINDING_IDS = [
  'reachable', 'https', 'parked', 'viewport_meta', 'mobile_overflow', 'tap_targets', 'text_size', 'load_time', 'page_weight', 'layout_shift',
  'title', 'meta_description', 'h1', 'og_tags', 'lang', 'structured_data', 'navigation', 'phone_visible', 'email_visible', 'whatsapp_link',
  'contact_form', 'cta_clear', 'booking', 'online_store', 'copyright_year', 'legacy_tech', 'font_count', 'images_alt', 'contrast', 'a11y', 'broken_links', 'languages'
] as const;
export type FindingId = (typeof FINDING_IDS)[number];

export interface Finding {
  id: FindingId;
  area: Area;
  /** pass / warn / fail are judgements against a published rule. info is a neutral fact. unknown means the check could not run. */
  status: 'pass' | 'warn' | 'fail' | 'info' | 'unknown';
  title: string;
  /** What was observed, in plain words, including the measurement. No assumptions about the business. */
  detail: string;
  value?: string | number | boolean | null;
}

export interface AnalysisScores {
  mobile: number | null;
  performance: number | null;
  design: number | null;
  accessibility: number | null;
  seo: number | null;
  conversion: number | null;
  overall: number | null;
}

export interface Detected {
  technologies: string[];
  phones: string[];
  emails: string[];
  whatsapp: string[];
  socials: { network: string; url: string }[];
  languages: string[];
  booking: string[];
  store: string[];
}

export type WebsiteCheckResult = 'found' | 'not_found' | 'error' | 'not_run';
export interface WebsiteCheck {
  /** e.g. source_listing, email_domain, name_domain, page_load, manual_search */
  check: string;
  result: WebsiteCheckResult;
  detail: string;
  at: string;
}

export interface ScoreFactor {
  id: string;
  label: string;
  weight: number;
  /** 0 to 1, or null when there is no evidence either way. A null factor scores zero and lowers confidence. */
  value: number | null;
  points: number;
  reason: string;
  /** False when the factor cannot apply, e.g. mobile quality of a business without a website. Its weight is left out. */
  applicable: boolean;
}
export interface ScoreBreakdown {
  score: number;
  confidence: number;
  factors: ScoreFactor[];
  version: number;
}

export interface EvidenceItem {
  id: string;
  statement: string;
  source: string;
  at: string | null;
  finding?: FindingId;
  /** Set on website findings: whether the check found a problem. */
  ok?: boolean;
}

export interface AnalystContent {
  summary: string;
  presence: string;
  /** Each observed item cites evidence ids. */
  observed: { text: string; evidence: string[] }[];
  /** Inferences, always shown as assumptions. */
  assumptions: string[];
  opportunities: { title: string; why: string; evidence: string[] }[];
  solutions: { service: ServiceId; itemId: string; name: string; reason: string; low: number; high: number; weeks: [number, number] }[];
  scope: string;
  complexity: 'low' | 'medium' | 'high';
  complexityReason: string;
  approach: string;
  questions: string[];
  portfolio: { id: string; name: string; url: string | null; reason: string }[];
}
