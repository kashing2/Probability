'use client';
import { ArrowRight, Check } from 'lucide-react';
import Link from 'next/link';
import type { DailyReport } from '@/lib/automation';
import { errorText, useApi } from '@/lib/client';
import { num } from '@/lib/format';
import type { Recommendation } from '@/lib/recommendations';
import { STAGES, type StageId } from '@/lib/stages';
import type { Business, FollowUp } from '@/lib/types';
import { SampleBadge, Score, SiteBadge } from '../lead';
import { useViewer } from '../shell';
import { buttonClass, cx, ErrorNote, PageHeader, Panel, Skeleton } from '../ui';
import { useTr } from '../i18n';

interface Data {
  stages: { stage: StageId; n: number }[];
  money: { open: number; open_n: number; won: number; won_n: number };
  top: Business[];
  recommendations: Recommendation[];
  follow_ups: { items: (FollowUp & { business_name: string })[]; counts: { overdue: number; today: number } };
  report: { id: string; day: string; content: DailyReport; created_at: string } | null;
  next_run: { name: string; next_run_at: string } | null;
  setup: { leads: boolean; analysed: boolean; concept: boolean; drafted: boolean; follow_up: boolean; scheduled: boolean };
  jobs: { active: number; failed: number };
  listings: { rows: number; release: string; finished_at: string } | null;
}
const more = 'inline-flex shrink-0 whitespace-nowrap items-center gap-1 text-xs text-fg-3 hover:text-fg';

export function Overview() {
  const tr = useTr();
  const { name, org } = useViewer();
  const { data, error, mutate } = useApi<Data>('/api/overview', { refreshInterval: 60_000 });
  if (error) return <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote>;
  if (!data) return <div className="flex flex-col gap-4"><Skeleton className="h-8 w-64" /><Skeleton className="h-24" /><div className="grid gap-4 lg:grid-cols-2"><Skeleton className="h-80" /><Skeleton className="h-80" /></div></div>;
  const { overdue, today } = data.follow_ups.counts;
  const hour = Number(new Date().toLocaleString('en-GB', { hour: 'numeric', hour12: false, timeZone: org.timezone }));
  const line = [overdue && tr('{0} overdue follow-up{1}', overdue, overdue === 1 ? '' : 's'), today && tr('{0} due today', today), data.jobs.active && tr('{0} background job{1} running', data.jobs.active, data.jobs.active === 1 ? '' : 's'), data.jobs.failed && tr('{0} failed in the last day', data.jobs.failed)].filter(Boolean).join(tr(', '));
  return (
    <>
      <PageHeader title={tr(hour < 12 ? 'Good morning, {0}' : hour < 18 ? 'Good afternoon, {0}' : 'Good evening, {0}', name.split(' ')[0])} description={line ? `${line}.` : tr('Nothing is waiting for you.')} actions={<Link href="/discover" className={buttonClass('primary')}>{tr('Find businesses')}</Link>} />
      {(!data.setup.leads || !data.setup.analysed || !data.setup.drafted || !data.setup.follow_up) && <Start setup={data.setup} listings={data.listings} />}
      <Funnel stages={data.stages} money={data.money} currency={org.currency} />
      <div className="mt-4 grid grid-cols-[minmax(0,1fr)] items-start gap-4 lg:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
        <Panel title={tr('Strongest leads nobody has contacted')} bodyClass="" action={<Link href="/opportunities" className={more}>{tr('All opportunities')}<ArrowRight className="size-3" /></Link>}>
          {data.top.length ? (<ul>
              {data.top.map((b) => (
                <li key={b.id}>
                  <Link href={`/leads/${b.id}`} className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4 border-b border-line px-4 py-2.5 transition-colors last:border-b-0 hover:bg-slate sm:grid-cols-[minmax(0,1fr)_auto_auto]">
                    <span className="min-w-0"><span className="flex items-center gap-2"><span className="truncate text-sm font-medium">{b.name}</span>{b.is_sample && <SampleBadge />}</span><span className="block truncate text-xs text-fg-3">{tr.place(b)}</span></span>
                    <span className="max-sm:hidden"><SiteBadge status={b.website_status} listed={!!b.website_url} /></span>
                    <Score value={b.opportunity_score} confidence={b.score_confidence} />
                  </Link>
                </li>
              ))}
            </ul>) : <p className="p-4 text-sm text-fg-3">{tr('No saved leads are waiting. Search in Discover to add some.')}</p>}
        </Panel>
        <div className="flex flex-col gap-4">
          <Panel title={tr('Follow-ups')} bodyClass="" action={<Link href="/follow-ups" className={more}>{tr('Calendar')}<ArrowRight className="size-3" /></Link>}>
            {data.follow_ups.items.length ? (<ul>
                {data.follow_ups.items.map((f) => {
                  const late = new Date(f.due_at) < new Date();
                  return <li key={f.id}><Link href={`/leads/${f.business_id}`} className="flex items-baseline justify-between gap-4 border-b border-line px-4 py-2.5 text-sm transition-colors last:border-b-0 hover:bg-slate"><span className="min-w-0"><span className="block truncate">{f.title}</span><span className="block truncate text-xs text-fg-3">{f.business_name}</span></span><span className={cx('shrink-0 text-xs', late ? 'text-warn' : 'text-fg-3')}>{late ? `${tr.ago(f.due_at)}` : tr.dateTime(f.due_at, org.timezone)}</span></Link></li>;
                })}
              </ul>) : <p className="p-4 text-sm text-fg-3">{tr('Nothing due by tomorrow.')}</p>}
          </Panel>
          {!!data.recommendations.length && (<Panel title={tr('Suggested next steps')} bodyClass="">
              <ul>{data.recommendations.map((r) => <li key={r.id}><Link href={`/leads/${r.business_id}`} className="block border-b border-line px-4 py-2.5 text-sm transition-colors last:border-b-0 hover:bg-slate"><span className="font-medium">{r.business_name}</span><span className="block text-xs text-fg-3">{tr(r.reason)}</span><span className="block text-xs text-fg-2">{tr(r.action)}</span></Link></li>)}</ul>
            </Panel>)}
          <Panel title={tr('Daily discovery')} action={<Link href="/automation" className={more}>{tr('Automation')}<ArrowRight className="size-3" /></Link>}>
            {data.report ? (<p className="text-sm text-fg-2">{tr('Last report {0}: {1} new lead{2} saved, {3} website{4} checked', tr.date(data.report.created_at, org.timezone), data.report.content.created, data.report.content.created === 1 ? '' : 's', data.report.content.analysed, data.report.content.analysed === 1 ? '' : 's')}{data.report.content.shortlist[0] ? <>{tr('. Top of the list:')}{' '}<Link href={`/leads/${data.report.content.shortlist[0].id}`} className="text-fg underline">{data.report.content.shortlist[0].name}</Link></> : ''}.</p>) : <p className="text-sm text-fg-3">{tr('No report yet. A schedule can look for new businesses every morning and leave you a shortlist.')}</p>}
            {data.next_run && <p className="mt-1.5 text-xs text-fg-3">{tr('Next run: {0}, {1}', data.next_run.name, tr.dateTime(data.next_run.next_run_at, org.timezone))}</p>}
          </Panel>
        </div>
      </div>
    </>
  );
}

/** The pipeline as one proportional strip, so the shape of the work is visible before any number is read. */
function Funnel({ stages, money: m, currency }: { stages: Data['stages']; money: Data['money']; currency: string }) {
  const tr = useTr();
  const n = new Map(stages.map((s) => [s.stage, s.n]));
  const total = stages.reduce((s, x) => s + x.n, 0);
  const shown = STAGES.filter((s) => n.get(s.id));
  return (
    <section aria-label={tr('Pipeline')} className="panel p-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-10 gap-y-2">
        <p className="text-sm"><span className="tnum text-xl font-semibold">{num(total)}</span> <span className="text-fg-3">{tr('lead{0}', total === 1 ? '' : 's')}</span></p>
        <p className="text-sm"><span className="tnum text-xl font-semibold">{tr.money(m.open, currency)}</span> <span className="text-fg-3">{tr('in {0} open deal{1}, not yet revenue', m.open_n, m.open_n === 1 ? '' : 's')}</span></p>
        <p className="text-sm"><span className="tnum text-xl font-semibold">{tr.money(m.won, currency)}</span> <span className="text-fg-3">{tr('won this month')}</span></p>
      </div>
      {total > 0 && (<>
          <div className="mt-4 flex h-2 gap-[2px] overflow-hidden rounded-full" aria-hidden>{shown.map((s) => <span key={s.id} style={{ background: s.color, flexGrow: n.get(s.id), minWidth: 6 }} />)}</div>
          <ul className="mt-3 flex flex-wrap gap-x-5 gap-y-1 text-xs text-fg-3">{shown.map((s) => <li key={s.id}><Link href={`/leads?stage=${s.id}`} className="inline-flex min-h-6 items-center gap-1.5 hover:text-fg"><span className="size-2 rounded-full" style={{ background: s.color }} aria-hidden />{tr(s.label)} <span className="tnum text-fg-2">{n.get(s.id)}</span></Link></li>)}</ul>
        </>)}
    </section>
  );
}

function Start({ setup, listings }: Pick<Data, 'setup' | 'listings'>) {
  const tr = useTr();
  const steps: [boolean, string, string, string][] = [
    [setup.leads, tr('Add your first leads'), listings ? tr('Search {0} open listings, or import your own list.', num(listings.rows)) : tr('Import a list or enter a business. Listings have not been loaded yet.'), '/discover'],
    [setup.analysed, tr('Check a website'), tr('Open a lead and run the website check to get screenshots and findings.'), '/leads'],
    [setup.drafted, tr('Draft a message'), tr('Write a first message from the facts on record. Nothing is sent.'), '/leads'],
    [setup.follow_up, tr('Plan a follow-up'), tr('Set a date so the lead comes back to you.'), '/follow-ups']
  ];
  const next = steps.findIndex((s) => !s[0]);
  return (
    <ol className="panel mb-4 grid sm:grid-cols-2 xl:grid-cols-4" aria-label={tr('Getting started')}>
      {steps.map(([done, title, text, href], k) => (
        <li key={title} className="border-line max-sm:border-b max-sm:last:border-b-0 xl:border-r xl:last:border-r-0">
          <Link href={href} className={cx('flex h-full gap-3 p-4 transition-colors hover:bg-slate', done && 'text-fg-3')}>
            <span className={cx('tnum flex size-5 shrink-0 items-center justify-center rounded-full text-2xs font-semibold', done ? 'bg-steel text-good' : k === next ? 'bg-violet text-white' : 'border border-line-strong text-fg-3')}>{done ? <Check className="size-3" aria-label={tr('Done')} /> : k + 1}</span>
            <span className="min-w-0"><span className="block text-sm font-medium">{title}</span><span className="block text-xs text-fg-3">{text}</span></span>
          </Link>
        </li>
      ))}
    </ol>
  );
}
