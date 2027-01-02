'use client';
import { MoreHorizontal, Pause, Play, Plus, RotateCw, X } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { cronText, JOB_LABEL, type DailyReport, type JobView, type Schedule } from '@/lib/automation';
import { api, errorText, useApi } from '@/lib/client';
import { num } from '@/lib/format';
import { PRESENCE_LABEL } from '@/lib/query';
import { industryById, tradeById } from '@/lib/taxonomy';
import { Score } from '../lead';
import { useViewer } from '../shell';
import { Badge, Button, buttonClass, cx, Dialog, Empty, ErrorNote, IconButton, Menu, MenuItem, PageHeader, Panel, Skeleton, useToast } from '../ui';
import { ScheduleDialog } from './schedule-dialog';
import { useTr, type RichTr } from '../i18n';

interface Report { id: string; day: string; content: DailyReport; created_at: string; schedule: string | null }
interface Jobs { items: JobView[]; counts: { queued: number; running: number; failed: number }; worker_alive: boolean }
const STATUS: Record<JobView['status'], { label: string; color: string }> = {
  queued: { label: 'Waiting', color: '#71717a' }, running: { label: 'Running', color: '#6d7ff2' }, succeeded: { label: 'Done', color: '#3fb27f' }, failed: { label: 'Failed', color: '#e5484d' }, cancelled: { label: 'Cancelled', color: '#71717a' }
};
const describe = (tr: RichTr, s: Schedule) => {
  const c = s.config.criteria;
  const what = tr.list([...c.trades.map((t) => tradeById.get(t)?.label), ...c.industries.filter((i) => !c.trades.some((t) => tradeById.get(t)?.industry === i)).map((i) => industryById.get(i)?.label.en)]) || tr('Any business');
  return tr('{0} in {1}{2}{3}', what, tr(c.place?.name ?? 'Malaysia'), c.presence === 'any' ? '' : tr(', ') + tr(PRESENCE_LABEL[c.presence].toLowerCase()), c.keyword ? tr(', named "{0}"', c.keyword) : '');
};

/** "Mon, Wed at 08:00", with the days in the chosen language. */
const cronLabel = (tr: RichTr, cron: string) => {
  const [days, time] = cronText(cron).split(' at ');
  return time ? tr('{0} at {1}', tr.list(days!.split(', ')), time) : tr(days);
};

export function Automation() {
  const tr = useTr();
  const { can, org } = useViewer();
  const toast = useToast();
  const write = can('automation.write');
  const schedules = useApi<{ items: Schedule[] }>('/api/schedules');
  const reports = useApi<{ items: Report[] }>('/api/reports');
  const jobs = useApi<Jobs>('/api/jobs?limit=30', { refreshInterval: (d) => (d && d.counts.queued + d.counts.running ? 2500 : 15_000), onSuccess: () => { if (reports.data) void reports.mutate(); } });
  const [editing, setEditing] = useState<Schedule | 'new' | null>(null);
  const [removing, setRemoving] = useState<Schedule | null>(null);
  const [report, setReport] = useState<string | null>(null);
  const act = async (fn: () => Promise<unknown>, done: string) => {
    try { await fn(); toast(done); void schedules.mutate(); void jobs.mutate(); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  const active = jobs.data ? jobs.data.counts.queued + jobs.data.counts.running : 0;
  // The worker reports every 20 seconds.
  const silent = jobs.data && !jobs.data.worker_alive;
  const open = reports.data?.items.find((r) => r.id === report) ?? reports.data?.items[0];
  return (
    <>
      <PageHeader title={tr('Automation')} description={tr('Let KODE SCOUT look for new businesses while you work. It finds, checks and ranks them, and leaves you a report. It never contacts anyone.')}
        actions={write && <Button variant="primary" onClick={() => setEditing('new')}><Plus className="size-4" />{tr('New schedule')}</Button>} />
      {silent && <div className="mb-4"><ErrorNote>{tr('The background worker is not running, so schedules and website checks are waiting. Start it with “npm run worker”.')}</ErrorNote></div>}
      <div className="grid grid-cols-[minmax(0,1fr)] items-start gap-4 xl:grid-cols-[minmax(0,1fr)_minmax(0,1.25fr)]">
        <div className="flex flex-col gap-4">
          <Panel title={tr('Schedules')} bodyClass="">
            {schedules.error ? <div className="p-4"><ErrorNote onRetry={() => schedules.mutate()}>{tr(errorText(schedules.error))}</ErrorNote></div> : !schedules.data ? <Skeleton className="m-4 h-20" /> : !schedules.data.items.length ? (<Empty title={tr('No schedules yet')} action={write && <Button onClick={() => setEditing('new')}>{tr('Create the first one')}</Button>}>{tr('For example: every weekday at 8:00, find 25 clinics in Selangor without a website and check the best 10.')}</Empty>) : (<ul>
                {schedules.data.items.map((s) => (
                  <li key={s.id} className="flex items-start gap-3 border-b border-line px-4 py-3 last:border-b-0">
                    <div className="min-w-0 flex-1">
                      <p className="flex flex-wrap items-center gap-2 text-sm font-medium">{s.name}<Badge color={s.enabled ? '#3fb27f' : '#71717a'}>{s.enabled ? tr('On') : tr('Paused')}</Badge></p>
                      <p className="mt-0.5 text-xs text-fg-2">{describe(tr, s)}</p>
                      <p className="mt-0.5 text-xs text-fg-3">{tr('{0}. Up to {1} new leads and {2} website checks a run.', cronLabel(tr, s.cron), s.config.maxNew, s.config.maxAnalyses)}</p>
                      <p className="mt-0.5 text-xs text-fg-3">{s.enabled && s.next_run_at ? tr('Next run {0}', tr.dateTime(s.next_run_at, org.timezone)) : tr('Will not run until resumed')}{s.last_run_at ? tr(', last {0}', tr.ago(s.last_run_at)) : ''}</p>
                    </div>
                    {write && (<div className="flex shrink-0">
                        <IconButton label={s.enabled ? tr('Pause {0}', s.name) : tr('Resume {0}', s.name)} onClick={() => act(() => api(`/api/schedules/${s.id}`, { method: 'PATCH', body: { enabled: !s.enabled } }), s.enabled ? tr('Schedule paused.') : tr('Schedule resumed.'))}>{s.enabled ? <Pause /> : <Play />}</IconButton>
                        <Menu label={tr('More for {0}', s.name)} trigger={<span className="flex size-8 items-center justify-center rounded-md text-fg-3 hover:bg-slate hover:text-fg"><MoreHorizontal className="size-4" /></span>}>
                          {(close) => (<>
                            <MenuItem onClick={() => { close(); void act(() => api(`/api/schedules/${s.id}/run`, { method: 'POST' }), tr('Run queued.')); }}>{tr('Run now')}</MenuItem>
                            <MenuItem onClick={() => { close(); setEditing(s); }}>{tr('Edit')}</MenuItem>
                            <MenuItem danger onClick={() => { close(); setRemoving(s); }}>{tr('Delete')}</MenuItem>
                          </>)}
                        </Menu>
                      </div>)}
                  </li>
                ))}
              </ul>)}
          </Panel>
          <Panel title={tr('Background jobs')} bodyClass="" action={<span className="text-xs text-fg-3">{active ? tr('{0} in progress', active) : tr('Idle')}</span>}>
            {jobs.error ? <div className="p-4"><ErrorNote onRetry={() => jobs.mutate()}>{tr(errorText(jobs.error))}</ErrorNote></div> : !jobs.data ? <Skeleton className="m-4 h-20" /> : !jobs.data.items.length ? <p className="p-4 text-sm text-fg-3">{tr('Nothing has run yet.')}</p> : (<ul tabIndex={0} aria-label={tr('Background jobs')} className="max-h-[30rem] overflow-y-auto">
                {jobs.data.items.map((j) => {
                  const live = j.status === 'queued' || j.status === 'running';
                  const share = j.progress.total ? Math.round(((j.progress.done ?? 0) / j.progress.total) * 100) : null;
                  return (
                    <li key={j.id} className="border-b border-line px-4 py-2.5 last:border-b-0">
                      <div className="flex items-center gap-2">
                        <span className="min-w-0 flex-1 truncate text-sm">{tr(JOB_LABEL[j.kind]) || j.kind}{j.subject && <span className="text-fg-3">, {tr(j.subject)}</span>}</span>
                        <Badge color={STATUS[j.status].color}>{j.cancel_requested && j.status === 'running' ? tr('Stopping') : tr(STATUS[j.status].label)}</Badge>
                        {can('leads.write') && live && !j.cancel_requested && <IconButton label={tr('Cancel')} className="size-7" onClick={() => act(() => api(`/api/jobs/${j.id}`, { body: { action: 'cancel' } }), tr('Cancelling.'))}><X /></IconButton>}
                        {can('leads.write') && (j.status === 'failed' || j.status === 'cancelled') && <IconButton label={tr('Try again')} className="size-7" onClick={() => act(() => api(`/api/jobs/${j.id}`, { body: { action: 'retry' } }), tr('Queued again.'))}><RotateCw /></IconButton>}
                      </div>
                      <p className={cx('mt-0.5 text-xs', j.status === 'failed' ? 'text-bad' : 'text-fg-3')}>{j.status === 'running' ? (tr(j.progress.message) || tr('Starting')) : j.status === 'queued' && j.error ? tr('Trying again soon. {0}', tr(j.error)) : j.status === 'failed' ? tr(j.error) : tr.dateTime(j.finished_at ?? j.created_at, org.timezone)}</p>
                      {j.status === 'running' && share !== null && <div className="mt-1.5 h-1 overflow-hidden rounded-full bg-steel" role="progressbar" aria-valuenow={share} aria-valuemin={0} aria-valuemax={100} aria-label={tr('Progress')}><span className="block h-full rounded-full bg-violet transition-[width] duration-500" style={{ width: `${share}%` }} /></div>}
                    </li>
                  );
                })}
              </ul>)}
          </Panel>
        </div>
        <Panel title={open ? tr('Report for {0}', tr.date(open.created_at, org.timezone)) : tr('Reports')} action={reports.data && reports.data.items.length > 1 && (<Menu label={tr('Earlier reports')} trigger={<span className={buttonClass('secondary', 'sm')}>{tr('Earlier reports')}</span>}>{(close) => reports.data!.items.map((r) => <MenuItem key={r.id} onClick={() => { close(); setReport(r.id); }}>{tr.dateTime(r.created_at, org.timezone)}<span className="text-fg-3">{r.schedule}</span></MenuItem>)}</Menu>)}>
          {reports.error ? <ErrorNote onRetry={() => reports.mutate()}>{tr(errorText(reports.error))}</ErrorNote> : !reports.data ? <Skeleton className="h-60" /> : open ? <ReportView r={open} /> : <Empty title={tr('No reports yet')}>{tr('Each scheduled run ends with a report: what was found, what was checked, and who is worth a look first.')}</Empty>}
        </Panel>
      </div>
      {editing && <ScheduleDialog schedule={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); void schedules.mutate(); }} />}
      <Dialog open={!!removing} onClose={() => setRemoving(null)} title={tr('Delete this schedule?')} size="sm" footer={<><Button onClick={() => setRemoving(null)}>{tr('Keep it')}</Button><Button variant="danger" onClick={() => { const s = removing!; setRemoving(null); void act(() => api(`/api/schedules/${s.id}`, { method: 'DELETE' }), tr('Schedule deleted.')); }}>{tr('Delete')}</Button></>}>
        <p className="text-sm text-fg-2">{tr('{0} will no longer run. Leads and reports it already created stay.', removing?.name)}</p>
      </Dialog>
    </>
  );
}

function ReportView({ r }: { r: Report }) {
  const tr = useTr();
  const c = r.content;
  const facts: [string, number | null][] = [[tr('Matching businesses'), c.found], [tr('New leads saved'), c.created], [tr('Websites checked'), c.analysed], [tr('Confirmed without a website'), c.websites_confirmed_missing], [tr('Possible duplicates'), c.possible_duplicates], [tr('Follow-ups due'), c.follow_ups_due]];
  return (
    <div className="flex flex-col gap-5">
      <dl className="grid grid-cols-2 gap-x-6 gap-y-3 sm:grid-cols-3">{facts.map(([l, v]) => <div key={l}><dt className="text-xs text-fg-3">{tr(l)}</dt><dd className="tnum text-lg font-semibold">{v === null ? tr('n/a') : num(v)}</dd></div>)}</dl>
      <section>
        <h3 className="mb-1 text-xs font-medium text-fg-3">{tr('Shortlist')}</h3>
        {c.shortlist.length ? (<ol>{c.shortlist.map((s) => <li key={s.id} className="border-t border-line"><Link href={`/leads/${s.id}`} className="-mx-2 flex items-start justify-between gap-4 rounded px-2 py-2 transition-colors hover:bg-slate"><span className="min-w-0"><span className="block truncate text-sm font-medium">{s.name}</span><span className="block text-xs text-fg-3">{tr.list(s.place.split(', '))}</span><span className="block text-xs text-fg-2">{tr(s.reason)}</span></span><Score value={s.score} confidence={s.confidence} /></Link></li>)}</ol>) : <p className="text-sm text-fg-3">{tr('No new leads in this run.')}</p>}
      </section>
      {!!c.recommendations.length && <section><h3 className="mb-1 text-xs font-medium text-fg-3">{tr('Suggested next steps with existing leads')}</h3><ul className="flex flex-col gap-2 text-sm">{c.recommendations.map((x) => <li key={x.business_id}><Link href={`/leads/${x.business_id}`} className="font-medium hover:underline">{x.business_name}</Link> <span className="text-fg-2">{tr(x.reason)} {tr(x.action)}</span></li>)}</ul></section>}
      {!!c.notes.length && <ul className="flex flex-col gap-1 border-t border-line pt-3 text-xs text-fg-3">{c.notes.map((n) => <li key={n}>{tr(n)}</li>)}</ul>}
    </div>
  );
}
