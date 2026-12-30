import type { Criteria } from './query';

/** What a scheduled discovery run does. Quotas are per run and always enforced. */
export interface ScheduleConfig {
  provider: string;
  criteria: Criteria;
  /** Most new businesses to save in one run. */
  maxNew: number;
  /** Most websites to check in one run. 0 = none. */
  maxAnalyses: number;
  /** Size of the shortlist in the report. */
  shortlist: number;
}
export interface Schedule {
  id: string;
  name: string;
  cron: string;
  timezone: string;
  config: ScheduleConfig;
  enabled: boolean;
  next_run_at: string | null;
  last_run_at: string | null;
}
export interface DailyReport {
  found: number | null;
  examined: number;
  created: number;
  matched: number;
  possible_duplicates: number;
  analysed: number;
  not_analysed: number;
  /** Checks that ended without learning anything, for example because this server's network blocked the site. */
  unreached?: number;
  websites_confirmed_missing: number;
  shortlist: { id: string; name: string; place: string; score: number; confidence: number; checked?: boolean; reason: string }[];
  follow_ups_due: number;
  recommendations: { business_id: string; business_name: string; reason: string; action: string }[];
  notes: string[];
}
export interface JobView {
  id: string;
  kind: string;
  status: 'queued' | 'running' | 'succeeded' | 'failed' | 'cancelled';
  attempts: number;
  max_attempts: number;
  progress: { message?: string; done?: number; total?: number };
  result: Record<string, unknown> | null;
  error: string | null;
  cancel_requested: boolean;
  subject: string | null;
  created_at: string;
  started_at: string | null;
  finished_at: string | null;
}
export const JOB_LABEL: Record<string, string> = {
  analyze_site: 'Website check', concept_screenshots: 'Concept screenshots', concept_export: 'Concept export', discovery_run: 'Discovery run', dataset_sync: 'Listing data update', retention: 'Clean-up', rescore: 'Score update'
};
export const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/** The form offers a time and days of the week. Cron is how that is stored. */
export function toCron(time: string, days: number[]) {
  const [h, m] = time.split(':').map(Number) as [number, number];
  const d = [...new Set(days)].sort();
  return `${m} ${h} * * ${d.length === 7 || !d.length ? '*' : d.map((x) => (x + 1) % 7).sort().join(',')}`;
}
export function fromCron(cron: string): { time: string; days: number[] } | null {
  const m = /^(\d{1,2}) (\d{1,2}) \* \* (\*|[0-7](?:,[0-7])*)$/.exec(cron);
  if (!m) return null;
  return { time: `${m[2]!.padStart(2, '0')}:${m[1]!.padStart(2, '0')}`, days: m[3] === '*' ? [0, 1, 2, 3, 4, 5, 6] : m[3]!.split(',').map((x) => (Number(x) + 6) % 7).sort() };
}
export function cronText(cron: string) {
  const c = fromCron(cron);
  if (!c) return cron;
  const same = (a: number[]) => c.days.join() === a.join();
  return `${same([0, 1, 2, 3, 4, 5, 6]) ? 'Every day' : same([0, 1, 2, 3, 4]) ? 'Weekdays' : c.days.map((d) => DAYS[d]).join(', ')} at ${c.time}`;
}
