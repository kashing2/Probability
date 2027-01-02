'use client';
import { ChevronDown } from 'lucide-react';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { SERVICE_IDS, SERVICE_LABEL } from '@/lib/catalogue';
import { LOST_REASONS, stageById, STAGES, type StageId } from '@/lib/stages';
import type { Business, Deal } from '@/lib/types';
import type { ServiceId } from '@/lib/taxonomy';
import { StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, Checkbox, cx, Dialog, ErrorNote, Field, Input, Select, Skeleton, useToast } from '../ui';
import { useRefresh } from './hooks';
import { useTr } from '../i18n';

export type StageLead = Pick<Business, 'id' | 'name' | 'stage'> & Partial<Pick<Business, 'recommended_services'>>;
interface Move { lead: StageLead; to: StageId; position?: number }

/** Moves that need an answer from the person first. */
export const asksFirst = (from: StageId, to: StageId) => from !== to && (['won', 'lost', 'dnc'].includes(to) || from === 'dnc');

/**
 * One place for every stage change: the select, the table and the board. `move` either saves at once or opens the
 * dialog that the new stage needs. `onSettled` receives the saved lead, or null when it was cancelled or refused.
 */
export function useStageMove(onSettled?: (saved: Business | null, move: Move) => void) {
  const tr = useTr();
  const [pending, setPending] = useState<Move | null>(null);
  const refresh = useRefresh();
  const toast = useToast();
  const save = async (m: Move, run: () => Promise<Business>) => {
    const b = await run();
    onSettled?.(b, m);
    void refresh(m.lead.id);
    return b;
  };
  const move = (lead: StageLead, to: StageId, position?: number) => {
    const m = { lead, to, position };
    if (asksFirst(lead.stage, to)) return setPending(m);
    save(m, () => api<Business>(`/api/businesses/${lead.id}/stage`, { body: { stage: to, position } })).catch((e) => {
      toast(tr(errorText(e)), { tone: 'error' });
      onSettled?.(null, m);
    });
  };
  const cancel = () => {
    if (pending) onSettled?.(null, pending);
    setPending(null);
  };
  const confirm = async (body: object, path: 'stage' | 'won') => {
    const m = pending!;
    await save(m, () => api<Business>(`/api/businesses/${m.lead.id}/${path}`, { body: { ...body, position: m.position } }));
    setPending(null);
    toast(tr('{0} moved to {1}.', m.lead.name, tr(stageById[m.to].label)));
  };
  const dialog = pending && (pending.to === 'won' ? <WonDialog move={pending} onCancel={cancel} onConfirm={confirm} /> : pending.to === 'lost' ? <LostDialog title={tr('Mark {0} as lost', pending.lead.name)} onCancel={cancel} onConfirm={(r) => confirm({ stage: 'lost', lost_reason: r }, 'stage')} /> : <DncDialog move={pending} onCancel={cancel} onConfirm={confirm} />);
  return { move, dialog, busy: !!pending };
}

function useSubmit(run: () => Promise<unknown>) {
  const tr = useTr();
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  return { ...state, submit: async () => {
    set({ busy: true });
    try { await run(); } catch (e) { set({ error: tr(errorText(e)) }); }
  } };
}

export function LostDialog({ title, onCancel, onConfirm, note = 'Open deals are closed as lost with the same reason. The reasons feed your analytics.' }: { title: string; note?: string; onCancel: () => void; onConfirm: (reason: string) => Promise<unknown> }) {
  const tr = useTr();
  const [reason, setReason] = useState('');
  const [detail, setDetail] = useState('');
  const { busy, error, submit } = useSubmit(() => onConfirm(detail.trim() ? `${reason}: ${detail.trim()}` : reason));
  return (
    <Dialog open onClose={onCancel} title={title} size="sm" footer={<><Button onClick={onCancel}>{tr('Cancel')}</Button><Button variant="primary" disabled={!reason} busy={busy} onClick={submit}>{tr('Mark as lost')}</Button></>}>
      <fieldset className="flex flex-col gap-0.5">
        <legend className="mb-2 text-xs font-medium text-fg-2">{tr('What was the reason?')}</legend>
        {LOST_REASONS.map((r, i) => (
          <label key={r} className={cx('flex h-8 max-md:h-10 cursor-pointer items-center gap-2.5 rounded-md px-2.5 text-sm transition-colors', reason === r ? 'bg-steel text-fg' : 'text-fg-2 hover:bg-slate')}>
            <input ref={(e) => { if (!i) e?.setAttribute('autofocus', ''); }} type="radio" name="lost" value={r} checked={reason === r} onChange={() => setReason(r)} className="size-3.5 accent-violet" />{tr(r)}
          </label>
        ))}
      </fieldset>
      <Field label={tr('Details (optional)')} className="mt-3">{(id) => <Input id={id} disabled={!reason} value={detail} maxLength={160} onChange={(e) => setDetail(e.target.value)} />}</Field>
      <p className="mt-3 text-xs text-fg-3">{tr(note)}</p>
      {error && <div className="mt-3"><ErrorNote>{error}</ErrorNote></div>}
    </Dialog>
  );
}

function WonDialog({ move, onCancel, onConfirm }: { move: Move; onCancel: () => void; onConfirm: (body: object, path: 'won') => Promise<unknown> }) {
  const tr = useTr();
  const { data, error: loadError } = useApi<{ items: Deal[] }>(`/api/businesses/${move.lead.id}/deals`, { revalidateOnMount: true });
  const [edited, setEdited] = useState<Record<string, string>>({});
  const [service, setService] = useState<ServiceId>((move.lead.recommended_services?.[0] as ServiceId) ?? 'website');
  const [value, setValue] = useState('');
  const open = data?.items.filter((d) => d.status === 'open') ?? [];
  const won = data?.items.filter((d) => d.status === 'won') ?? [];
  const amount = (d: Deal) => edited[d.id] ?? String(d.value);
  const create = !!data && !open.length && (!won.length || value !== '');
  const values = [...open.map(amount), ...(create ? [value] : [])];
  const valid = !!data && values.every((v) => v !== '' && Number(v) >= 0);
  const { busy, error, submit } = useSubmit(() =>
    onConfirm({ deals: open.map((d) => ({ id: d.id, value: Number(amount(d)) })), new_deal: create ? { title: SERVICE_LABEL[service].en, service, value: Number(value) } : null }, 'won')
  );
  return (
    <Dialog open onClose={onCancel} title={tr('Mark {0} as won', move.lead.name)} size="sm" footer={<><Button onClick={onCancel}>{tr('Cancel')}</Button><Button variant="primary" disabled={!valid} busy={busy} onClick={submit}>{tr('Mark as won')}</Button></>}>
      {!data ? (loadError ? <ErrorNote>{tr(loadError.message)}</ErrorNote> : <Skeleton className="h-20" />) : (<div className="flex flex-col gap-3">
          {open.length > 0 && <p className="text-sm text-fg-2">{tr('Confirm the final value of {0}. They are recorded as won today.', open.length === 1 ? tr('the open deal') : tr('all {0} open deals', open.length))}</p>}
          {open.map((d) => (
            <Field key={d.id} label={`${d.title} (RM)`}>{(id) => <Input id={id} type="number" min={0} step="any" inputMode="decimal" className="tnum" value={amount(d)} onChange={(e) => setEdited({ ...edited, [d.id]: e.target.value })} />}</Field>
          ))}
          {!open.length && (<>
              <p className="text-sm text-fg-2">{won.length ? tr('Already recorded as won: {0}. Add another deal only if there is one.', tr.money(won.reduce((s, d) => s + d.value, 0))) : tr('This lead has no deal yet. Record what was sold.')}</p>
              <div className="grid grid-cols-2 gap-3">
                <Field label={tr('Service')}>{(id) => <Select id={id} value={service} onChange={(e) => setService(e.target.value as ServiceId)}>{SERVICE_IDS.map((s) => <option key={s} value={s}>{tr(SERVICE_LABEL[s].en)}</option>)}</Select>}</Field>
                <Field label={tr('Final value (RM)')}>{(id) => <Input id={id} type="number" min={0} step="any" inputMode="decimal" className="tnum" value={value} onChange={(e) => setValue(e.target.value)} autoFocus />}</Field>
              </div>
            </>)}
          {error && <ErrorNote>{error}</ErrorNote>}
        </div>)}
    </Dialog>
  );
}

function DncDialog({ move, onCancel, onConfirm }: { move: Move; onCancel: () => void; onConfirm: (body: object, path: 'stage') => Promise<unknown> }) {
  const tr = useTr();
  const lifting = move.lead.stage === 'dnc';
  const { can } = useViewer();
  const [clear, setClear] = useState(false);
  const { busy, error, submit } = useSubmit(() => onConfirm({ stage: move.to, clear_contacts: clear || undefined }, 'stage'));
  return (
    <Dialog open onClose={onCancel} title={lifting ? tr('Allow contact with {0}?', move.lead.name) : tr('Do not contact {0}?', move.lead.name)} size="sm"
      footer={<><Button onClick={onCancel}>{tr('Cancel')}</Button><Button variant={lifting ? 'primary' : 'danger'} busy={busy} onClick={submit}>{lifting ? tr('Move to {0}', tr(stageById[move.to].label)) : tr('Mark do not contact')}</Button></>}>
      {lifting ? (<div className="flex flex-col gap-3 text-sm text-fg-2">
          <p>{tr('This lead was marked do not contact. Move it back only if the business asked to hear from you again.')}</p>
          {can('leads.delete') ? (<>
              <Checkbox checked={clear} onChange={(e) => setClear(e.target.checked)} label={tr('Also take its phone, email and website off the do-not-contact list')} />
              <p className="text-xs text-fg-3">{tr('While they stay on the list, no message can be drafted for this lead. Details shared with another do-not-contact lead stay on it.')}</p>
            </>) : <p>{tr('Its phone, email and website stay on the do-not-contact list until a manager removes them.')}</p>}
        </div>) : (<ul className="flex list-disc flex-col gap-1.5 pl-4 text-sm text-fg-2">
          <li>{tr('Its phone, email and website go on your do-not-contact list, also for records found later.')}</li>
          <li>{tr('Open follow-ups are cancelled and message drafts are discarded.')}</li>
          <li>{tr('Outgoing contact can no longer be logged or planned.')}</li>
        </ul>)}
      {error && <div className="mt-3"><ErrorNote>{error}</ErrorNote></div>}
    </Dialog>
  );
}

/** Current stage as a badge that is also a native select, so it works by keyboard, by touch and inside scrolling tables. */
export function StagePicker({ stage, label, onPick, disabled, className }: { stage: StageId; label: string; onPick: (to: StageId) => void; disabled?: boolean; className?: string }) {
  const tr = useTr();
  return (
    <span className={cx('group/stage relative inline-flex max-w-full items-center rounded has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-violet-hi', className)}>
      <span className="inline-flex h-6 max-w-full items-center gap-1.5 rounded bg-slate px-1.5 text-2xs font-medium text-fg-2 transition-colors group-hover/stage:bg-steel group-hover/stage:text-fg">
        <span className="size-1.5 shrink-0 rounded-full" style={{ background: stageById[stage].color }} aria-hidden />
        <span className="truncate">{tr(stageById[stage].label)}</span>
        <ChevronDown className="size-3 shrink-0 text-fg-3" aria-hidden />
      </span>
      <select aria-label={label} value={stage} disabled={disabled} onChange={(e) => onPick(e.target.value as StageId)} className="absolute inset-0 w-full cursor-pointer opacity-0 disabled:cursor-default">
        {STAGES.map((s) => <option key={s.id} value={s.id}>{tr(s.label)}</option>)}
      </select>
    </span>
  );
}

export function StageSelect({ business, onChange, className }: { business: StageLead; onChange?: (b: Business) => void; className?: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const [target, setTarget] = useState<StageId | null>(null);
  const { move, dialog } = useStageMove((saved) => { setTarget(null); if (saved) onChange?.(saved); });
  if (!can('leads.write')) return <StageBadge stage={business.stage} />;
  return (
    <>
      <StagePicker className={className} stage={target && !dialog ? target : business.stage} label={tr('Stage of {0}', business.name)} disabled={!!target} onPick={(to) => { if (to === business.stage) return; setTarget(to); move(business, to); }} />
      {dialog}
    </>
  );
}
