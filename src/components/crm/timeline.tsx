'use client';
import { ArrowDownLeft, ArrowUpRight, Trash2 } from 'lucide-react';
import { useState } from 'react';
import useSWRInfinite from 'swr/infinite';
import { api, errorText, qs, useApi } from '@/lib/client';
import { fromInput, klDay, klTime, toInput } from '@/lib/dates';
import { stageById, type StageId } from '@/lib/stages';
import type { Activity, Business } from '@/lib/types';
import { StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, cx, ErrorNote, Field, IconButton, Input, Panel, Segmented, Select, Skeleton, Textarea, useToast } from '../ui';
import { useRefresh } from './hooks';
import { kindOf, OUTCOMES, REPLIES } from './labels';
import { useStageMove } from './stage-select';
import { useTr } from '../i18n';

type Item = Activity & { user_name: string | null };
const LOG_KINDS = ['note', 'call', 'whatsapp', 'email', 'instagram', 'facebook', 'meeting', 'visit'] as const;

/** Everything that happened with a lead, newest first, and a composer to record what happens outside KODE SCOUT. */
export function Timeline({ businessId }: { businessId: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const { data: detail } = useApi<{ business: Business }>(`/api/businesses/${businessId}`);
  const { data, error, size, setSize, mutate, isValidating } = useSWRInfinite<{ items: Item[]; more: boolean }>(
    (i, prev) => (prev && !prev.more ? null : `/api/businesses/${businessId}/activities${qs({ before: i ? prev?.items.at(-1)?.at : undefined })}`),
    (p: string) => api(p), { revalidateOnFocus: false }
  );
  const items = data?.flatMap((p) => p.items) ?? [];
  const days = [...new Set(items.map((a) => klDay(a.at)))];
  return (
    <Panel title={tr('Timeline')} bodyClass="">
      {can('leads.write') && detail && <Composer key={businessId} lead={detail.business} onSaved={() => void mutate()} />}
      {error && !data ? <div className="p-3"><ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote></div>
        : !data ? <div className="flex flex-col gap-3 p-4"><Skeleton className="h-10" /><Skeleton className="h-10" /><Skeleton className="h-10" /></div>
          : !items.length ? <p className="px-4 py-6 text-sm text-fg-3">{tr('Nothing has been recorded yet. Log a note, a call or a reply above.')}</p>
            : (<div className="px-4 pb-3 pt-1">
                {days.map((d) => (
                  <section key={d} aria-label={tr.dayLabel(d)}>
                    <h3 className="pb-1 pt-3 text-xs font-medium text-fg-3">{d === klDay() ? tr('Today') : tr.dayLabel(d, { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })}</h3>
                    <ul>{items.filter((a) => klDay(a.at) === d).map((a) => <Entry key={a.id} item={a} onRemoved={() => void mutate()} />)}</ul>
                  </section>
                ))}
                {data.at(-1)?.more && <Button size="sm" className="mt-2" busy={isValidating} onClick={() => setSize(size + 1)}>{tr('Show older entries')}</Button>}
              </div>)}
    </Panel>
  );
}

function Entry({ item: a, onRemoved }: { item: Item; onRemoved: () => void }) {
  const tr = useTr();
  const { can, userId } = useViewer();
  const toast = useToast();
  const refresh = useRefresh();
  const { icon: Icon, past } = kindOf(a.type);
  const { from, to } = a.meta as { from?: StageId; to?: StageId };
  const removable = !['stage', 'system'].includes(a.type) && can('leads.write') && (a.user_id === userId || can('leads.delete'));
  const remove = async () => {
    try {
      await api(`/api/activities/${a.id}`, { method: 'DELETE' });
      toast(tr('Entry removed.'));
      onRemoved();
      void refresh(a.business_id);
    } catch (e) {
      toast(tr(errorText(e)), { tone: 'error' });
    }
  };
  return (
    <li className="group relative flex gap-3 pb-3 last:pb-1">
      <span className="absolute bottom-0 left-3 top-7 w-px bg-line group-last:hidden" aria-hidden />
      <span className={cx('z-[1] flex size-6 shrink-0 items-center justify-center rounded-full border border-line bg-slate', a.direction === 'in' ? 'text-good' : 'text-fg-3')}><Icon className="size-3" aria-hidden /></span>
      <div className="min-w-0 flex-1 pt-0.5">
        <div className="flex min-w-0 flex-wrap items-center gap-x-1.5 gap-y-1 text-sm leading-5">
          {a.type === 'stage' && to && stageById[to] ? <>{tr.rich('Moved {0} to', from && stageById[from] && <>{tr('from')}{' '}<StageBadge stage={from} /></>)}{' '}<StageBadge stage={to} /></> : (<span className="inline-flex items-center gap-1 font-medium">{a.type === 'system' ? tr(a.body) : tr(past[a.direction ?? 'out'])}{a.direction === 'in' ? <ArrowDownLeft className="size-3 text-good" aria-hidden /> : a.direction === 'out' ? <ArrowUpRight className="size-3 text-fg-3" aria-hidden /> : null}</span>)}
          {a.outcome && <span className="text-fg-2">{tr(a.outcome)}</span>}
        </div>
        {a.body && a.type !== 'system' && <p className="mt-0.5 whitespace-pre-wrap break-words text-sm text-fg-2">{a.body}</p>}
        <p className="tnum mt-0.5 text-2xs text-fg-3">{klTime(a.at)}{a.user_name ? `, ${a.user_name}` : ''}</p>
      </div>
      {removable && <IconButton label={tr('Remove entry')} onClick={remove} className="size-7 opacity-0 focus-visible:opacity-100 group-hover:opacity-100 max-md:opacity-60 [&_svg]:size-3.5"><Trash2 /></IconButton>}
    </li>
  );
}

function Composer({ lead, onSaved }: { lead: Business; onSaved: () => void }) {
  const tr = useTr();
  const blocked = lead.do_not_contact;
  const [type, setType] = useState<(typeof LOG_KINDS)[number]>('note');
  const [direction, setDirection] = useState<'out' | 'in'>('out');
  const [outcome, setOutcome] = useState('');
  const [body, setBody] = useState('');
  const [when, setWhen] = useState('');
  const [state, set] = useState<{ busy?: boolean; error?: string; suggest?: StageId | null; notice?: string | null }>({});
  const refresh = useRefresh();
  const { move, dialog } = useStageMove((b) => { if (b) { set({}); onSaved(); } });
  const note = type === 'note';
  const dir = blocked ? 'in' : direction;
  const save = async () => {
    set({ busy: true });
    try {
      const r = await api<{ suggested_stage: StageId | null; notice: string | null }>(`/api/businesses/${lead.id}/activities`, { body: { type, direction: note ? null : dir, outcome: note ? null : outcome || null, body: body.trim() || null, at: when ? fromInput(when) : undefined } });
      setBody(''); setOutcome(''); setWhen('');
      set({ suggest: r.suggested_stage, notice: r.notice });
      onSaved();
      void refresh(lead.id);
    } catch (e) {
      set({ error: tr(errorText(e)) });
    }
  };
  return (
    <div className="border-b border-line p-3">
      <div role="radiogroup" aria-label={tr('What happened')} className="-mx-1 mb-2 flex gap-0.5 overflow-x-auto px-1 py-0.5">
        {LOG_KINDS.map((k) => {
          const { icon: Icon, label } = kindOf(k);
          return <button key={k} type="button" role="radio" aria-checked={type === k} onClick={() => { setType(k); setOutcome(''); }} className={cx('inline-flex h-7 shrink-0 items-center gap-1.5 rounded px-2 text-xs transition-colors max-md:h-10', type === k ? 'bg-steel text-fg' : 'text-fg-3 hover:bg-slate hover:text-fg')}><Icon className="size-3.5" aria-hidden />{tr(label)}</button>;
        })}
      </div>
      {!note && (<div className="mb-2 flex flex-wrap items-end gap-2">
          <Segmented label={tr('Direction')} value={dir} onChange={(v) => { setDirection(v); setOutcome(''); }} items={blocked ? [{ id: 'in', label: tr('They contacted us') }] : [{ id: 'out', label: tr('We contacted them') }, { id: 'in', label: tr('They contacted us') }]} />
          <Select aria-label={tr('Outcome')} value={outcome} onChange={(e) => setOutcome(e.target.value)} className="min-w-40 max-w-56 flex-1"><option value="">{tr('Outcome (optional)')}</option>{(dir === 'in' ? REPLIES : OUTCOMES[type]!).map((o) => <option key={o}>{tr(o)}</option>)}</Select>
        </div>)}
      {!note && blocked && <p className="mb-2 text-xs text-fg-3">{tr('This business is marked do not contact, so only notes and incoming contact can be logged.')}</p>}
      <Textarea aria-label={note ? tr('Note') : tr('Details')} value={body} maxLength={5000} onChange={(e) => setBody(e.target.value)} className="min-h-16" placeholder={note ? tr('Write a note for your team') : dir === 'in' ? tr('What did they say?') : tr('What was said or sent?')}
        onKeyDown={(e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) void save(); }} />
      <div className="mt-2 flex flex-wrap items-end justify-between gap-2">
        {when ? <Field label={tr('When (Kuala Lumpur time)')}>{(id) => <Input id={id} type="datetime-local" max={toInput(new Date())} value={when} onChange={(e) => setWhen(e.target.value)} />}</Field>
          : <button type="button" onClick={() => setWhen(toInput(new Date()))} className="h-8 text-xs text-fg-3 hover:text-fg">{tr('Happened just now. Change time')}</button>}
        <Button variant="primary" size="sm" className="h-8" busy={state.busy} disabled={note && !body.trim()} onClick={save}>{note ? tr('Add note') : tr('Log contact')}</Button>
      </div>
      {state.error && <div className="mt-2"><ErrorNote>{tr(state.error)}</ErrorNote></div>}
      {state.notice && <p role="status" className="mt-2 rounded-md border border-[#4d3a14] bg-[#1c1608] px-3 py-2 text-sm text-[#e6c37a]">{tr(state.notice)}</p>}
      {state.suggest && state.suggest !== lead.stage && (<div role="status" className="mt-2 flex flex-wrap items-center gap-2 rounded-md bg-slate px-3 py-2 text-sm text-fg-2">
          <span className="mr-auto">{tr('Move this lead from {0} to {1}?', tr(stageById[lead.stage].label), tr(stageById[state.suggest].label))}</span>
          <Button size="sm" variant="ghost" onClick={() => set({})}>{tr('Not now')}</Button>
          <Button size="sm" onClick={() => move(lead, state.suggest!)}>{tr('Move')}</Button>
        </div>)}
      {dialog}
    </div>
  );
}
