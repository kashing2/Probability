import type { AnalysisScores, Detected, Finding } from '@/lib/intel';
import type { WebsiteStatus } from '@/lib/stages';

export interface ViewportMetrics {
  /** Milliseconds from the start of navigation. Null when the browser did not report it. */
  ttfb: number | null;
  fcp: number | null;
  lcp: number | null;
  load: number | null;
  cls: number | null;
  bytes: number;
  requests: number;
}
/** Lab measurements: one page load per screen size from the server that runs KODE SCOUT. Real visitors will see other numbers. */
export interface SiteMetrics extends ViewportMetrics {
  measured: 'lab';
  mobile: ViewportMetrics | null;
  axe: { critical: number; serious: number; moderate: number; minor: number } | null;
  maturity: number | null;
  http_status: number | null;
}

/** What the page script reads from the DOM. Comes from an untrusted page: strings are clipped and never trusted as markup. */
export interface PageFacts {
  title: string;
  description: string;
  lang: string;
  h1: string[];
  og: string[];
  siteName: string;
  jsonLd: string[];
  viewport: string | null;
  generator: string;
  quirks: boolean;
  text: string;
  textLength: number;
  links: LinkFact[];
  buttons: ButtonFact[];
  forms: FormFact[];
  passwordFields: number;
  navLinks: number;
  navLandmark: boolean;
  scripts: string[];
  frames: string[];
  images: { total: number; missingAlt: number };
  fonts: string[];
  hreflang: string[];
  /** Phone numbers in WhatsApp addresses anywhere in the page source. */
  whatsappRefs: string[];
  jquery: string;
  legacy: { flash: number; frameset: number; fontTags: number; marquee: number; center: number; tables: number; nestedTables: number; textInTables: number };
}
export interface LinkFact { href: string; text: string; top: number; visible: boolean }
export interface ButtonFact { text: string; top: number; visible: boolean }
export interface FormFact { action: string; text: string; fields: number; textarea: boolean; date: boolean; search: boolean; password: boolean; email: boolean }

export interface MobileFacts {
  scrollWidth: number;
  layoutWidth: number;
  /** Pixels a visitor can scroll sideways. 0 when the page hides its overflow. */
  sideScroll: number;
  /** Below 1 when the phone has to shrink the page to fit. */
  scale: number;
  targets: { total: number; small: number };
  textChars: number;
  smallTextChars: number;
}

export interface AxeSummary { contrast: number; rules: { id: string; impact: string; help: string; nodes: number }[] }
export interface LinkCheck { checked: number; broken: { url: string; status: number }[] }

/** What the trade normally needs. Without it a missing booking function is reported as a neutral fact. */
export interface Expectations { booking: boolean; store: boolean }

export interface Shot { label: 'desktop' | 'tablet' | 'mobile' | 'desktop-full' | 'mobile-full'; data: Buffer; width: number; height: number }

export interface SiteReport {
  status: Exclude<WebsiteStatus, 'not_found'>;
  /** Plain sentence on how the status was reached. */
  explanation: string;
  finalUrl: string | null;
  title: string | null;
  findings: Finding[];
  scores: AnalysisScores;
  metrics: SiteMetrics;
  detected: Detected;
  maturity: number | null;
  shots: Shot[];
  /** Addresses the page tried to reach that the network guard refused. */
  blockedHosts: string[];
}
