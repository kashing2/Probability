'use client';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { qs, useApi } from '@/lib/client';
import { addDays, addMonths, daysBetween, klDay, klTime, monthGrid, startOfDay, weekStart } from '@/lib/dates';
import { num } from '@/lib/format';
import type { RecRule, Recommendation } from '@/lib/recommendations';
import { stageById } from '@/lib/stages';
import { SampleBadge, StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, cx, Empty, ErrorNote, IconButton, PageHeader, Panel, Segmented, Select, Skeleton, Tabs } from '../ui';
import { useUrlFilters } from './filters';
import { FollowUpDialog, type Plan } from './follow-up-forms';
import { FollowUpRow, type FollowUpItem } from './follow-up-row';
import { useMembers, useWide } from './hooks';
import { kindOf } from './labels';
import { useStageMove } from './stage-select';
import { useTr } from '../i18n';

type Data = { items: FollowUpItem[]; counts: { overdue: number; today: number } };
const EXTRA = ['tab', 'view', 'day', 'status'] as const;
const NOTHING = <div className="flex flex-col gap-2 p-4"><Skeleton className="h-9" /><Skeleton className="h-9" /><Skeleton className="h-9" /></div>;

export function FollowUpsView() {
  const tr = useTr();
  const [params, setParams] = useUrlFilters(EXTRA);
  const members = useMembers();
  const tab = (params.tab ?? 'today') as 'today' | 'calendar' | 'list';
  const assigned = params.assigned ?? '';
  const set = (o: Record<string, string>) => setParams({ ...params, ...o });
  return (
    <div>
      <PageHeader title={tr('Follow-ups')} description={tr('What to do today, and what is planned. Nothing is sent from here.')}
        actions={members.length > 1 && <span className="w-44"><Select aria-label={tr('Show follow-ups of')} value={assigned} onChange={(e) => set({ assigned: e.target.value })} ><option value="">{tr('Whole team')}</option><option value="me">{tr('Only mine')}</option><option value="none">{tr('Not assigned')}</option>{members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</Select></span>} />
      <div className="mb-4"><Tabs label={tr('View')} value={tab} onChange={(t) => set({ tab: t === 'today' ? '' : t })} items={[{ id: 'today', label: tr('Today') }, { id: 'calendar', label: tr('Calendar') }, { id: 'list', label: tr('All') }]} /></div>
      {tab === 'today' ? <Today assigned={assigned} /> : tab === 'calendar' ? <Calendar assigned={assigned} view={params.view === 'week' ? 'week' : 'month'} day={/^\d{4}-\d\d-\d\d$/.test(params.day ?? '') ? params.day! : klDay()} set={set} /> : <All assigned={assigned} status={params.status === 'done' ? 'done' : 'open'} set={set} />}
    </div>
  );
}

const Rows = ({ items }: { items: FollowUpItem[] }) => <ul className="divide-y divide-line">{items.map((f) => <FollowUpRow key={f.id} item={f} />)}</ul>;

function Today({ assigned }: { assigned: string }) {
  const tr = useTr();
  const today = klDay();
  const { data, error, mutate } = useApi<Data>(`/api/follow-ups${qs({ done: 'false', assigned, to: startOfDay(addDays(today, 8)).toISOString() })}`);
  const recs = useApi<{ items: Recommendation[] }>(`/api/follow-ups/recommendations${qs({ assigned })}`);
  const items = data?.items ?? [];
  const group = (f: FollowUpItem) => (klDay(f.due_at) < today ? 'late' : klDay(f.due_at) === today ? 'today' : 'next');
  const [late, now, next] = ['late', 'today', 'next'].map((g) => items.filter((f) => group(f) === g)) as [FollowUpItem[], FollowUpItem[], FollowUpItem[]];
  return (
    <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)]">
      <div className="flex flex-col gap-5">
        {error && !data && <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote>}
        {late.length > 0 && <Panel title={<span className="flex items-center gap-2">{tr('Overdue')}<span className="tnum text-xs font-normal text-bad">{num(late.length)}</span></span>} bodyClass=""><Rows items={late} /></Panel>}
        <Panel title={<span className="flex items-center gap-2">{tr.dayLabel(today, { weekday: 'long', day: 'numeric', month: 'long' })}<span className="tnum text-xs font-normal text-fg-3">{now.length || ''}</span></span>} bodyClass="">
          {!data ? !error && NOTHING : now.length ? <Rows items={now} /> : <p className="px-4 py-6 text-sm text-fg-3">{late.length ? tr('Nothing else is planned for today.') : tr('Nothing is planned for today. The suggestions may give you a start.')}</p>}
        </Panel>
        {next.length > 0 && <Panel title={tr('Next 7 days')} bodyClass=""><Rows items={next} /></Panel>}
      </div>
      <Suggestions items={recs.data?.items} error={tr(recs.error?.message)} retry={() => recs.mutate()} />
    </div>
  );
}

const RULE: Record<RecRule, string> = {
  meeting_tomorrow: 'Meeting tomorrow', reply_waiting: 'Reply waiting', proposal_silent: 'Quiet proposal', no_next_step: 'No next step', later_due: 'Back from later', no_reply: 'No reply yet', limit_reached: 'Contact limit reached', later_undated: 'No return date', never_contacted: 'Strong new lead'
};
function Suggestions({ items, error, retry }: { items?: Recommendation[]; error?: string; retry: () => void }) {
  const tr = useTr();
  const { can } = useViewer();
  const [plan, setPlan] = useState<Recommendation | null>(null);
  const { move, dialog } = useStageMove();
  return (
    <Panel title={tr('Suggested')} bodyClass="">
      <p className="border-b border-line px-4 py-2.5 text-xs text-fg-3">{tr('From fixed rules over what your team has logged. Do-not-contact leads and leads you contacted too recently are left out.')}</p>
      {error && !items ? <div className="p-3"><ErrorNote onRetry={retry}>{error}</ErrorNote></div> : !items ? NOTHING : !items.length ? <p className="px-4 py-6 text-sm text-fg-3">{tr('No suggestions right now. They appear when a lead goes quiet, replies, or has no next step.')}</p> : (<ul className="divide-y divide-line">
          {items.map((r) => (
            <li key={r.id} className="px-4 py-3">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-1"><Link href={`/leads/${r.business_id}`} className="min-w-0 truncate text-sm font-medium hover:underline">{r.business_name}</Link>{r.is_sample && <SampleBadge />}<StageBadge stage={r.stage} /><span className="ml-auto text-2xs text-fg-3">{tr(RULE[r.rule])}</span></div>
              <p className="mt-1 text-sm text-fg-2">{tr(r.reason)}</p>
              <p className="mt-0.5 text-sm text-fg-3">{tr(r.action)}</p>
              {can('leads.write') && (r.follow_up || r.move_to) && (<div className="mt-2 flex flex-wrap gap-1.5">
                  {r.follow_up && <Button size="sm" onClick={() => setPlan(r)}>{tr('Schedule {0}', r.follow_up.kind === 'task' ? tr('a task') : r.follow_up.kind === 'email' ? tr('an email') : r.follow_up.kind === 'whatsapp' ? tr('a WhatsApp message') : tr(`a ${r.follow_up.kind}`))}</Button>}
                  {r.move_to && <Button size="sm" variant="ghost" onClick={() => move({ id: r.business_id, name: r.business_name, stage: r.stage }, r.move_to!)}>{tr('Move to {0}', tr(stageById[r.move_to].label))}</Button>}
                </div>)}
            </li>
          ))}
        </ul>)}
      {plan && <FollowUpDialog businessId={plan.business_id} businessName={plan.business_name} initial={plan.follow_up as Partial<Plan>} onClose={() => setPlan(null)} />}
      {dialog}
    </Panel>
  );
}

const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
function Calendar({ assigned, view, day, set }: { assigned: string; view: 'month' | 'week'; day: string; set: (o: Record<string, string>) => void }) {
  const tr = useTr();
  const wide = useWide();
  const today = klDay();
  const days = view === 'month' ? monthGrid(day) : Array.from({ length: 7 }, (_, i) => addDays(weekStart(day), i));
  const { data, error, mutate } = useApi<Data>(`/api/follow-ups${qs({ assigned, from: startOfDay(days[0]!).toISOString(), to: startOfDay(addDays(days.at(-1)!, 1)).toISOString(), limit: 1000 })}`);
  const by = new Map<string, FollowUpItem[]>();
  for (const f of data?.items ?? []) by.set(klDay(f.due_at), [...(by.get(klDay(f.due_at)) ?? []), f]);
  const step = (n: number) => set({ day: view === 'month' ? addMonths(day, n) : addDays(day, 7 * n) });
  const month = day.slice(0, 7);
  const title = view === 'month' ? tr.dayLabel(day, { month: 'long', year: 'numeric' }) : tr('{0} to {1}', tr.dayLabel(days[0]!, { day: 'numeric', month: 'short' }), tr.dayLabel(days[6]!, { day: 'numeric', month: 'short', year: 'numeric' }));
  const cap = view === 'month' ? 3 : 12;
  const chosen = by.get(day) ?? [];
  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center gap-2">
        <IconButton label={tr('Previous {0}', tr(view))} onClick={() => step(-1)} className="border border-line-strong"><ChevronLeft /></IconButton>
        <IconButton label={tr('Next {0}', tr(view))} onClick={() => step(1)} className="border border-line-strong"><ChevronRight /></IconButton>
        <h2 className="mr-auto px-1 text-base" aria-live="polite">{title}</h2>
        {day !== today && <Button size="sm" onClick={() => set({ day: '' })}>{tr('Go to today')}</Button>}
        <Segmented label={tr('Range')} value={view} onChange={(v) => set({ view: v === 'month' ? '' : v })} items={[{ id: 'month', label: tr('Month') }, { id: 'week', label: tr('Week') }]} />
      </div>
      {error && !data && <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote>}
      {(wide || view === 'month') && (<div className={cx('panel overflow-hidden transition-opacity', !data && 'opacity-60')}>
          <div className="grid grid-cols-7 border-b border-line bg-coal text-xs text-fg-3">{DAYS.map((d) => <span key={d} className="px-2 py-1.5 max-md:text-center">{wide ? tr(d) : tr(d[0])}</span>)}</div>
          <div className="grid grid-cols-7">
            {days.map((d, i) => {
              const items = by.get(d) ?? [];
              const outside = view === 'month' && d.slice(0, 7) !== month;
              const open = items.filter((f) => !f.done_at).length;
              return (
                <div key={d} className={cx('relative min-w-0 border-line', i % 7 !== 6 && 'border-r', i < days.length - 7 && 'border-b', view === 'week' ? 'min-h-72' : 'min-h-26 max-md:min-h-13', d === day && 'bg-slate/70', outside && 'bg-coal')}>
                  <button type="button" onClick={() => set({ day: d })} aria-label={tr('{0}, {1} open', tr.dayLabel(d, { weekday: 'long', day: 'numeric', month: 'long' }), open)} aria-pressed={d === day} className="flex h-8 w-full items-center px-1.5 max-md:h-13 max-md:flex-col max-md:justify-center max-md:gap-1 before:absolute before:inset-0 before:content-[''] hover:before:bg-white/[0.025]">
                    <span className={cx('tnum flex size-5.5 items-center justify-center rounded-full text-xs', d === today ? 'bg-violet font-semibold text-white' : outside ? 'text-fg-3' : 'text-fg-2')}>{Number(d.slice(8))}</span>
                    <span className="flex h-1 gap-0.5 md:hidden">{items.slice(0, 3).map((f) => <span key={f.id} className={cx('size-1 rounded-full', f.done_at ? 'bg-fg-3' : daysBetween(f.due_at, today) > 0 ? 'bg-bad' : 'bg-violet-hi')} />)}</span>
                  </button>
                  {wide && <ul className="relative flex flex-col gap-0.5 px-1 pb-1.5">
                    {items.slice(0, cap).map((f) => { const { icon: Icon } = kindOf(f.kind); return (
                      <li key={f.id}><Link href={`/leads/${f.business_id}`} title={`${klTime(f.due_at)} ${f.title}, ${f.business_name}`} className={cx('flex h-5.5 items-center gap-1 rounded px-1 text-2xs transition-colors hover:bg-steel', f.done_at ? 'text-fg-3 line-through' : daysBetween(f.due_at, today) > 0 ? 'text-bad' : 'text-fg-2')}><Icon className="size-3 shrink-0" aria-hidden /><span className="tnum shrink-0 text-fg-3">{klTime(f.due_at)}</span><span className="truncate">{f.business_name}</span></Link></li>
                    ); })}
                    {items.length > cap && <li><button type="button" onClick={() => set({ day: d })} className="px-1 text-2xs text-fg-3 hover:text-fg">{tr('{0} more', items.length - cap)}</button></li>}
                  </ul>}
                </div>
              );
            })}
          </div>
        </div>)}
      {wide || view === 'month' ? (<Panel title={tr.dayLabel(day, { weekday: 'long', day: 'numeric', month: 'long' })} bodyClass="">{chosen.length ? <Rows items={chosen} /> : <p className="px-4 py-5 text-sm text-fg-3">{tr('Nothing planned on this day.')}</p>}</Panel>) : days.map((d) => <Panel key={d} title={<span className={cx(d === today && 'text-violet-soft')}>{tr.dayLabel(d, { weekday: 'long', day: 'numeric', month: 'short' })}</span>} bodyClass="">{by.get(d)?.length ? <Rows items={by.get(d)!} /> : <p className="px-4 py-2.5 text-xs text-fg-3">{tr('Nothing planned')}</p>}</Panel>)}
    </div>
  );
}

function All({ assigned, status, set }: { assigned: string; status: 'open' | 'done'; set: (o: Record<string, string>) => void }) {
  const tr = useTr();
  const { data, error, mutate } = useApi<Data>(`/api/follow-ups${qs({ assigned, done: String(status === 'done'), limit: 500 })}`);
  const items = data?.items ?? [];
  return (
    <div className="flex flex-col gap-3">
      <span><Segmented label={tr('Status')} value={status} onChange={(s) => set({ status: s === 'open' ? '' : s })} items={[{ id: 'open', label: tr('Still open') }, { id: 'done', label: tr('Completed') }]} /></span>
      <div className="panel overflow-hidden">
        {error && !data ? <div className="p-3"><ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote></div> : !data ? NOTHING
          : !items.length ? <Empty title={status === 'open' ? tr('No open follow-ups') : tr('Nothing completed yet')}>{status === 'open' ? tr('Schedule one from a lead, or from the suggestions under Today.') : tr('Completed follow-ups are kept here with their outcome.')}</Empty> : <Rows items={items} />}
      </div>
      {items.length === 500 && <p className="text-xs text-fg-3">{tr('Showing the first 500.')}</p>}
    </div>
  );
}
