'use client';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { addDays, fromInput, klDay, toInput } from '@/lib/dates';
import type { FollowUp } from '@/lib/types';
import { useViewer } from '../shell';
import { Button, Checkbox, cx, Dialog, ErrorNote, Field, Input, Select, Textarea, useToast } from '../ui';
import { useMembers, useRefresh } from './hooks';
import { kindOf, OUTCOMES } from './labels';
import { useTr } from '../i18n';

export const PLAN_KINDS = ['call', 'whatsapp', 'email', 'meeting', 'visit', 'task'] as const;
const at = (day: string, time = '10:00') => `${day}T${time}`;
const QUICK = [['Tomorrow', 1], ['In 3 days', 3], ['In 1 week', 7], ['In 1 month', 30]] as const;

export interface Plan { kind: string; title: string; due: string; assigned_to: string }
export const newPlan = (o: Partial<Plan> = {}): Plan => ({ kind: 'call', title: '', due: at(addDays(klDay(), 1)), assigned_to: '', ...o });

/** The fields shared by "new follow-up", "edit" and "schedule the next step". */
export function PlanFields({ plan, onChange, autoFocus }: { plan: Plan; onChange: (p: Plan) => void; autoFocus?: boolean }) {
  const tr = useTr();
  const members = useMembers();
  const today = klDay();
  return (
    <div className="flex flex-col gap-3">
      <div role="radiogroup" aria-label={tr('Type')} className="grid grid-cols-6 gap-1 rounded-md border border-line-strong bg-coal p-0.5">
        {PLAN_KINDS.map((k) => {
          const { icon: Icon, label } = kindOf(k);
          return (
            <button key={k} type="button" role="radio" aria-checked={plan.kind === k} onClick={() => onChange({ ...plan, kind: k })}
              className={cx('flex h-11 min-w-0 flex-col items-center justify-center gap-0.5 rounded text-2xs transition-colors', plan.kind === k ? 'bg-steel text-fg' : 'text-fg-3 hover:text-fg')}><Icon className="size-3.5" aria-hidden />{tr(label)}</button>
          );
        })}
      </div>
      <Field label={tr('What needs to be done')}>{(id) => <Input id={id} autoFocus={autoFocus} value={plan.title} maxLength={200} placeholder={tr('{0} about the website', tr(kindOf(plan.kind).label))} onChange={(e) => onChange({ ...plan, title: e.target.value })} />}</Field>
      <Field label={tr('When (Kuala Lumpur time)')}>
        {(id) => (
          <>
            <Input id={id} type="datetime-local" value={plan.due} onChange={(e) => onChange({ ...plan, due: e.target.value })} />
            <div className="flex flex-wrap gap-1">
              {QUICK.map(([label, n]) => {
                const day = addDays(today, n);
                const on = plan.due.slice(0, 10) === day;
                return <button key={label} type="button" aria-pressed={on} onClick={() => onChange({ ...plan, due: at(day, plan.due.slice(11, 16) || '10:00') })} className={cx('h-6 rounded px-2 text-2xs transition-colors max-md:h-9 max-md:px-3', on ? 'bg-steel text-fg' : 'bg-slate text-fg-3 hover:text-fg')}>{tr(label)}</button>;
              })}
            </div>
          </>
        )}
      </Field>
      {members.length > 1 && (<Field label={tr('Who')}>{(id) => <Select id={id} value={plan.assigned_to} onChange={(e) => onChange({ ...plan, assigned_to: e.target.value })}><option value="">{tr('Me')}</option>{members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</Select>}</Field>)}
    </div>
  );
}
export const planBody = (p: Plan, me: string) => ({ kind: p.kind, title: p.title.trim() || kindOf(p.kind).label, due_at: fromInput(p.due), assigned_to: p.assigned_to || me });
const complete = (p: Plan) => p.due.length >= 16;

export function FollowUpDialog({ businessId, businessName, initial, editing, onClose, onSaved }: { businessId: string; businessName: string; initial?: Partial<Plan>; editing?: FollowUp; onClose: () => void; onSaved?: () => void }) {
  const tr = useTr();
  const { userId } = useViewer();
  const [plan, setPlan] = useState(() => newPlan(editing ? { kind: editing.kind, title: editing.title, due: toInput(editing.due_at), assigned_to: editing.assigned_to ?? '' } : initial));
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const refresh = useRefresh();
  const toast = useToast();
  const save = async () => {
    set({ busy: true });
    try {
      const body = planBody(plan, userId);
      if (editing) await api(`/api/follow-ups/${editing.id}`, { method: 'PATCH', body });
      else await api('/api/follow-ups', { body: { ...body, business_id: businessId } });
      toast(editing ? tr('Follow-up changed.') : tr('Follow-up scheduled.'));
      void refresh(businessId);
      onSaved?.();
      onClose();
    } catch (e) {
      set({ error: tr(errorText(e)) });
    }
  };
  return (
    <Dialog open onClose={onClose} title={editing ? tr('Change follow-up') : tr('Follow up with {0}', businessName)} footer={<><Button onClick={onClose}>{tr('Cancel')}</Button><Button variant="primary" busy={state.busy} disabled={!complete(plan)} onClick={save}>{editing ? tr('Save') : tr('Schedule')}</Button></>}>
      <PlanFields plan={plan} onChange={setPlan} autoFocus />
      {state.error && <div className="mt-3"><ErrorNote>{tr(state.error)}</ErrorNote></div>}
    </Dialog>
  );
}

/** Closing a follow-up asks what happened and offers to plan the next one, so that leads do not go quiet by accident. */
export function CompleteDialog({ item, onClose, onSaved }: { item: FollowUp & { do_not_contact?: boolean }; onClose: () => void; onSaved?: () => void }) {
  const tr = useTr();
  const { userId } = useViewer();
  const contact = item.kind !== 'task';
  const [outcome, setOutcome] = useState('');
  const [note, setNote] = useState('');
  const [log, setLog] = useState(true);
  const [next, setNext] = useState<Plan | null>(null);
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const refresh = useRefresh();
  const toast = useToast();
  const save = async () => {
    set({ busy: true });
    try {
      await api(`/api/follow-ups/${item.id}`, { method: 'PATCH', body: { done: true, log, outcome: outcome || (contact ? null : 'Done'), note: note.trim() || null, next: next ? planBody(next, userId) : null } });
      toast(next ? tr('Done, and the next step is scheduled.') : tr('Follow-up done.'));
      void refresh(item.business_id);
      onSaved?.();
      onClose();
    } catch (e) {
      set({ error: tr(errorText(e)) });
    }
  };
  return (
    <Dialog open onClose={onClose} title={item.title} footer={<><Button onClick={onClose}>{tr('Cancel')}</Button><Button variant="primary" busy={state.busy} disabled={!!next && !complete(next)} onClick={save}>{next ? tr('Complete and schedule') : tr('Complete')}</Button></>}>
      <div className="flex flex-col gap-4">
        {item.business_name && <p className="-mt-1 text-sm text-fg-3">{item.business_name}</p>}
        {(OUTCOMES[item.kind]?.length ?? 0) > 0 && (<fieldset>
            <legend className="mb-1.5 text-xs font-medium text-fg-2">{tr('What happened?')}</legend>
            <div className="flex flex-wrap gap-1.5">
              {OUTCOMES[item.kind]!.map((o) => (
                <button key={o} type="button" aria-pressed={outcome === o} onClick={() => setOutcome(outcome === o ? '' : o)} className={cx('h-7.5 rounded-md border px-2.5 text-xs transition-colors max-md:h-10', outcome === o ? 'border-violet-hi bg-violet-tint text-fg' : 'border-line-strong text-fg-2 hover:bg-slate')}>{tr(o)}</button>
              ))}
            </div>
          </fieldset>)}
        <Field label={tr('Note (optional)')}>{(id) => <Textarea id={id} value={note} maxLength={5000} onChange={(e) => setNote(e.target.value)} />}</Field>
        <Checkbox checked={log} onChange={(e) => setLog(e.target.checked)} label={contact ? tr('Record it on the timeline as a contact ({0})', tr(kindOf(item.kind).label)) : tr('Record it on the timeline as a note')} />
        <div className="border-t border-line pt-3">
          <Checkbox checked={!!next} onChange={(e) => setNext(e.target.checked ? newPlan({ kind: item.kind, due: `${addDays(klDay(), 7)}T10:00`, assigned_to: item.assigned_to ?? '' }) : null)} label={tr('Schedule the next step')} />
          {next && <div className="mt-3"><PlanFields plan={next} onChange={setNext} autoFocus /></div>}
        </div>
        {state.error && <ErrorNote>{tr(state.error)}</ErrorNote>}
      </div>
    </Dialog>
  );
}
