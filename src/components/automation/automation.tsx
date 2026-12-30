'use client';
import { MoreHorizontal, Pause, Play, Plus, RotateCw, X } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { cronText, JOB_LABEL, type DailyReport, type JobView, type Schedule } from '@/lib/automation';
import { api, errorText, useApi } from '@/lib/client';
import { ago, date, dateTime, num } from '@/lib/format';
import { PRESENCE_LABEL } from '@/lib/query';
import { industryById, tradeById } from '@/lib/taxonomy';
import { Score } from '../lead';
import { useViewer } from '../shell';
import { Badge, Button, buttonClass, cx, Dialog, Empty, ErrorNote, IconButton, Menu, MenuItem, PageHeader, Panel, Skeleton, useToast } from '../ui';
import { ScheduleDialog } from './schedule-dialog';

interface Report { id: string; day: string; content: DailyReport; created_at: string; schedule: string | null }
interface Jobs { items: JobView[]; counts: { queued: number; running: number; failed: number }; worker_alive: boolean }
const STATUS: Record<JobView['status'], { label: string; color: string }> = {
  queued: { label: 'Waiting', color: '#71717a' }, running: { label: 'Running', color: '#6d7ff2' }, succeeded: { label: 'Done', color: '#3fb27f' }, failed: { label: 'Failed', color: '#e5484d' }, cancelled: { label: 'Cancelled', color: '#71717a' }
};
export const describe = (s: Schedule) => {
  const c = s.config.criteria;
  const what = [...c.trades.map((t) => tradeById.get(t)?.label), ...c.industries.filter((i) => !c.trades.some((t) => tradeById.get(t)?.industry === i)).map((i) => industryById.get(i)?.label.en)].filter(Boolean).join(', ') || 'Any business';
  return `${what} in ${c.place?.name ?? 'Malaysia'}${c.presence === 'any' ? '' : `, ${PRESENCE_LABEL[c.presence].toLowerCase()}`}${c.keyword ? `, named "${c.keyword}"` : ''}`;
};

export function Automation() {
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
    try { await fn(); toast(done); void schedules.mutate(); void jobs.mutate(); } catch (e) { toast(errorText(e), { tone: 'error' }); }
  };
  const active = jobs.data ? jobs.data.counts.queued + jobs.data.counts.running : 0;
  // The worker reports every 20 seconds.
  const silent = jobs.data && !jobs.data.worker_alive;
  const open = reports.data?.items.find((r) => r.id === report) ?? reports.data?.items[0];
  return (
    <>
      <PageHeader title="Automation" description="Let KODE SCOUT look for new businesses while you work. It finds, checks and ranks them, and leaves you a report. It never contacts anyone."
        actions={write && <Button variant="primary" onClick={() => setEditing('new')}><Plus className="size-4" />New schedule</Button>} />
      {silent && <div className="mb-4"><ErrorNote>The background worker is not running, so schedules and website checks are waiting. Start it with &ldquo;npm run worker&rdquo;.</ErrorNote></div>}
      <div className="grid grid-cols-[minmax(0,1fr)] items-start gap-4 xl:grid-cols-[minmax(0,1fr)_minmax(0,1.25fr)]">
        <div className="flex flex-col gap-4">
          <Panel title="Schedules" bodyClass="">
            {schedules.error ? <div className="p-4"><ErrorNote onRetry={() => schedules.mutate()}>{errorText(schedules.error)}</ErrorNote></div> : !schedules.data ? <Skeleton className="m-4 h-20" /> : !schedules.data.items.length ? (
              <Empty title="No schedules yet" action={write && <Button onClick={() => setEditing('new')}>Create the first one</Button>}>For example: every weekday at 8:00, find 25 clinics in Selangor without a website and check the best 10.</Empty>
            ) : (
              <ul>
                {schedules.data.items.map((s) => (
                  <li key={s.id} className="flex items-start gap-3 border-b border-line px-4 py-3 last:border-b-0">
                    <div className="min-w-0 flex-1">
                      <p className="flex flex-wrap items-center gap-2 text-sm font-medium">{s.name}<Badge color={s.enabled ? '#3fb27f' : '#71717a'}>{s.enabled ? 'On' : 'Paused'}</Badge></p>
                      <p className="mt-0.5 text-xs text-fg-2">{describe(s)}</p>
                      <p className="mt-0.5 text-xs text-fg-3">{cronText(s.cron)}. Up to {s.config.maxNew} new leads and {s.config.maxAnalyses} website checks a run.</p>
                      <p className="mt-0.5 text-xs text-fg-3">{s.enabled && s.next_run_at ? `Next ${dateTime(s.next_run_at, org.timezone)}` : 'Will not run until resumed'}{s.last_run_at ? `, last ${ago(s.last_run_at)}` : ''}</p>
                    </div>
                    {write && (
                      <div className="flex shrink-0">
                        <IconButton label={s.enabled ? `Pause ${s.name}` : `Resume ${s.name}`} onClick={() => act(() => api(`/api/schedules/${s.id}`, { method: 'PATCH', body: { enabled: !s.enabled } }), s.enabled ? 'Schedule paused.' : 'Schedule resumed.')}>{s.enabled ? <Pause /> : <Play />}</IconButton>
                        <Menu label={`More for ${s.name}`} trigger={<span className="flex size-8 items-center justify-center rounded-md text-fg-3 hover:bg-slate hover:text-fg"><MoreHorizontal className="size-4" /></span>}>
                          {(close) => (<>
                            <MenuItem onClick={() => { close(); void act(() => api(`/api/schedules/${s.id}/run`, { method: 'POST' }), 'Run queued.'); }}>Run now</MenuItem>
                            <MenuItem onClick={() => { close(); setEditing(s); }}>Edit</MenuItem>
                            <MenuItem danger onClick={() => { close(); setRemoving(s); }}>Delete</MenuItem>
                          </>)}
                        </Menu>
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </Panel>
          <Panel title="Background jobs" bodyClass="" action={<span className="text-xs text-fg-3">{active ? `${active} in progress` : 'Idle'}</span>}>
            {jobs.error ? <div className="p-4"><ErrorNote onRetry={() => jobs.mutate()}>{errorText(jobs.error)}</ErrorNote></div> : !jobs.data ? <Skeleton className="m-4 h-20" /> : !jobs.data.items.length ? <p className="p-4 text-sm text-fg-3">Nothing has run yet.</p> : (
              <ul className="max-h-[30rem] overflow-y-auto">
                {jobs.data.items.map((j) => {
                  const live = j.status === 'queued' || j.status === 'running';
                  const share = j.progress.total ? Math.round(((j.progress.done ?? 0) / j.progress.total) * 100) : null;
                  return (
                    <li key={j.id} className="border-b border-line px-4 py-2.5 last:border-b-0">
                      <div className="flex items-center gap-2">
                        <span className="min-w-0 flex-1 truncate text-sm">{JOB_LABEL[j.kind] ?? j.kind}{j.subject && <span className="text-fg-3">, {j.subject}</span>}</span>
                        <Badge color={STATUS[j.status].color}>{j.cancel_requested && j.status === 'running' ? 'Stopping' : STATUS[j.status].label}</Badge>
                        {can('leads.write') && live && !j.cancel_requested && <IconButton label="Cancel" className="size-7" onClick={() => act(() => api(`/api/jobs/${j.id}`, { body: { action: 'cancel' } }), 'Cancelling.')}><X /></IconButton>}
                        {can('leads.write') && (j.status === 'failed' || j.status === 'cancelled') && <IconButton label="Try again" className="size-7" onClick={() => act(() => api(`/api/jobs/${j.id}`, { body: { action: 'retry' } }), 'Queued again.')}><RotateCw /></IconButton>}
                      </div>
                      <p className={cx('mt-0.5 text-xs', j.status === 'failed' ? 'text-bad' : 'text-fg-3')}>{j.status === 'running' ? (j.progress.message ?? 'Starting') : j.status === 'queued' && j.error ? `Trying again soon. ${j.error}` : j.status === 'failed' ? j.error : dateTime(j.finished_at ?? j.created_at, org.timezone)}</p>
                      {j.status === 'running' && share !== null && <div className="mt-1.5 h-1 overflow-hidden rounded-full bg-steel" role="progressbar" aria-valuenow={share} aria-valuemin={0} aria-valuemax={100} aria-label="Progress"><span className="block h-full rounded-full bg-violet transition-[width] duration-500" style={{ width: `${share}%` }} /></div>}
                    </li>
                  );
                })}
              </ul>
            )}
          </Panel>
        </div>
        <Panel title={open ? `Report for ${date(open.created_at, org.timezone)}` : 'Reports'} action={reports.data && reports.data.items.length > 1 && (
          <Menu label="Earlier reports" trigger={<span className={buttonClass('secondary', 'sm')}>Earlier reports</span>}>{(close) => reports.data!.items.map((r) => <MenuItem key={r.id} onClick={() => { close(); setReport(r.id); }}>{dateTime(r.created_at, org.timezone)}<span className="text-fg-3">{r.schedule}</span></MenuItem>)}</Menu>
        )}>
          {reports.error ? <ErrorNote onRetry={() => reports.mutate()}>{errorText(reports.error)}</ErrorNote> : !reports.data ? <Skeleton className="h-60" /> : open ? <ReportView r={open} /> : <Empty title="No reports yet">Each scheduled run ends with a report: what was found, what was checked, and who is worth a look first.</Empty>}
        </Panel>
      </div>
      {editing && <ScheduleDialog schedule={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); void schedules.mutate(); }} />}
      <Dialog open={!!removing} onClose={() => setRemoving(null)} title="Delete this schedule?" size="sm" footer={<><Button onClick={() => setRemoving(null)}>Keep it</Button><Button variant="danger" onClick={() => { const s = removing!; setRemoving(null); void act(() => api(`/api/schedules/${s.id}`, { method: 'DELETE' }), 'Schedule deleted.'); }}>Delete</Button></>}>
        <p className="text-sm text-fg-2">{removing?.name} will no longer run. Leads and reports it already created stay.</p>
      </Dialog>
    </>
  );
}

function ReportView({ r }: { r: Report }) {
  const c = r.content;
  const facts: [string, number | null][] = [['Matching businesses', c.found], ['New leads saved', c.created], ['Websites checked', c.analysed], ['Confirmed without a website', c.websites_confirmed_missing], ['Possible duplicates', c.possible_duplicates], ['Follow-ups due', c.follow_ups_due]];
  return (
    <div className="flex flex-col gap-5">
      <dl className="grid grid-cols-2 gap-x-6 gap-y-3 sm:grid-cols-3">{facts.map(([l, v]) => <div key={l}><dt className="text-xs text-fg-3">{l}</dt><dd className="tnum text-lg font-semibold">{v === null ? 'n/a' : num(v)}</dd></div>)}</dl>
      <section>
        <h3 className="mb-1 text-xs font-medium text-fg-3">Shortlist</h3>
        {c.shortlist.length ? (
          <ol>{c.shortlist.map((s) => <li key={s.id} className="border-t border-line"><Link href={`/leads/${s.id}`} className="-mx-2 flex items-start justify-between gap-4 rounded px-2 py-2 transition-colors hover:bg-slate"><span className="min-w-0"><span className="block truncate text-sm font-medium">{s.name}</span><span className="block text-xs text-fg-3">{s.place}</span><span className="block text-xs text-fg-2">{s.reason}</span></span><Score value={s.score} confidence={s.confidence} /></Link></li>)}</ol>
        ) : <p className="text-sm text-fg-3">No new leads in this run.</p>}
      </section>
      {!!c.recommendations.length && <section><h3 className="mb-1 text-xs font-medium text-fg-3">Suggested next steps with existing leads</h3><ul className="flex flex-col gap-2 text-sm">{c.recommendations.map((x) => <li key={x.business_id}><Link href={`/leads/${x.business_id}`} className="font-medium hover:underline">{x.business_name}</Link> <span className="text-fg-2">{x.reason} {x.action}</span></li>)}</ul></section>}
      {!!c.notes.length && <ul className="flex flex-col gap-1 border-t border-line pt-3 text-xs text-fg-3">{c.notes.map((n) => <li key={n}>{n}</li>)}</ul>}
    </div>
  );
}
