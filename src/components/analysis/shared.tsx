'use client';
import type { AnalysisScores, Area, Detected, Finding, WebsiteCheck } from '@/lib/intel';
import { WEBSITE_STATUS, type WebsiteStatus } from '@/lib/stages';
import type { SiteMetrics } from '@/server/analyzer/types';
import { Badge, cx, Spinner } from '../ui';
import { useTr } from '../i18n';

export interface Job { id: string; status: 'queued' | 'running'; progress: { message?: string; done?: number; total?: number } }
export interface AnalysisSummary {
  id: string;
  business_id: string;
  url: string;
  final_url: string | null;
  status: 'queued' | 'running' | 'done' | 'failed';
  site_status: WebsiteStatus | null;
  scores: Partial<AnalysisScores>;
  explanation: string | null;
  error: string | null;
  created_at: string;
  finished_at: string | null;
  job: Job | null;
}
export interface ShotFile { id: string; label: string; width: number | null; height: number | null }
export interface AnalysisDetail {
  analysis: AnalysisSummary & { findings: Finding[]; metrics: Partial<SiteMetrics>; detected: Partial<Detected> };
  business: { id: string; name: string; is_sample: boolean; website_url: string | null; website_status: WebsiteStatus; digital_maturity: number | null };
  files: ShotFile[];
}
export interface AnalysisHistory {
  business: { name: string; website_url: string | null; website_status: WebsiteStatus; website_checks: WebsiteCheck[]; website_checked_at: string | null };
  items: (AnalysisSummary & { files: ShotFile[] })[];
  pending: (Job & { analysis_id: string | null }) | null;
}

export const isActive = (a: { status: string }) => a.status === 'queued' || a.status === 'running';
export const AREA_LABEL: Record<Area, string> = { availability: 'Availability', mobile: 'Mobile', performance: 'Speed', design: 'Design and age', accessibility: 'Accessibility', seo: 'Search', conversion: 'Enquiries', content: 'Content' };
export const SCORE_AREAS: { id: Exclude<keyof AnalysisScores, 'overall'>; label: string; short: string }[] = [
  { id: 'mobile', label: 'Mobile', short: 'Mobile' }, { id: 'performance', label: 'Speed', short: 'Speed' }, { id: 'design', label: 'Design and age', short: 'Design' }, { id: 'conversion', label: 'Enquiries', short: 'Enquiry' }, { id: 'seo', label: 'Search', short: 'Search' }, { id: 'accessibility', label: 'Accessibility', short: 'Access' }
];
/** Website quality, where high is good. The opposite direction of the opportunity score, so it uses its own colours. */
export const qualityColor = (n: number) => (n >= 80 ? 'var(--color-good)' : n >= 50 ? 'var(--color-warn)' : 'var(--color-bad)');
export const hostLabel = (u: string) => {
  try {
    const x = new URL(u);
    return x.hostname.replace(/^www\./, '') + (x.pathname.length > 1 ? x.pathname : '');
  } catch {
    return u;
  }
};

/** Result of one test. "unknown" after a test means it could not be judged, which differs from never having been checked. */
export function ResultBadge({ a }: { a: Pick<AnalysisSummary, 'status' | 'site_status'> }) {
  const tr = useTr();
  if (a.status === 'failed') return <Badge color="var(--color-bad)">{tr('Test failed')}</Badge>;
  if (isActive(a)) return <Badge>{a.status === 'queued' ? tr('Waiting') : tr('Running')}</Badge>;
  const s = a.site_status ?? 'unknown';
  return <Badge color={WEBSITE_STATUS[s].color}>{s === 'unknown' ? tr('Could not be tested') : s === 'verified' ? tr('Tested') : tr(WEBSITE_STATUS[s].label)}</Badge>;
}

export function Progress({ job, className }: { job: Job | null; className?: string }) {
  const tr = useTr();
  const p = job?.progress;
  const share = p?.total ? Math.max(0.04, (p.done ?? 0) / p.total) : 0.04;
  return (
    <div className={cx('min-w-0', className)} role="status">
      <p className="flex items-center gap-2 text-xs text-fg-2"><Spinner className="size-3" /><span className="truncate">{job?.status === 'running' ? (tr(p?.message) || tr('Starting')) : tr('Waiting for the background worker')}</span></p>
      <div className="mt-1.5 h-1 overflow-hidden rounded-full bg-steel"><div className="h-full rounded-full bg-violet transition-[width] duration-500" style={{ width: `${share * 100}%` }} /></div>
    </div>
  );
}
