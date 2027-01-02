'use client';
import { ChevronDown, X } from 'lucide-react';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { num } from '@/lib/format';
import { stageById, STAGES, type StageId } from '@/lib/stages';
import type { Member } from '@/lib/types';
import { useViewer } from '../shell';
import { Button, Dialog, ErrorNote, MenuItem, useToast } from '../ui';
import { useRefresh } from './hooks';
import { TagInput } from './pickers';
import { RowMenu } from './popover';
import { LostDialog } from './stage-select';
import { useTr } from '../i18n';

const MAX = 500;
type Ask = { kind: 'add_tags' | 'remove_tags' | 'delete' | 'lost' | 'dnc' };

export function BulkBar({ ids, members, total, onSelectAll, onClear, onDone }: { ids: string[]; members: Member[]; total: number; onSelectAll: () => void; onClear: () => void; onDone: () => void }) {
  const tr = useTr();
  const { can } = useViewer();
  const [ask, setAsk] = useState<Ask | null>(null);
  const [tags, setTags] = useState<string[]>([]);
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const toast = useToast();
  const refresh = useRefresh();
  const n = ids.length;
  const leads = tr(n === 1 ? '{0} lead' : '{0} leads', num(n));
  const run = async (body: object, text: (changed: number) => string) => {
    set({ busy: true });
    const r = await api<{ changed: number; skipped_dnc: number }>('/api/businesses/bulk', { body: { ids, ...body } });
    toast(`${r.changed ? text(r.changed) : tr('Nothing needed to change.')}${r.skipped_dnc ? tr(r.skipped_dnc === 1 ? ' {0} marked do not contact was left alone.' : ' {0} marked do not contact were left alone.', r.skipped_dnc) : ''}`);
    setAsk(null);
    setTags([]);
    set({});
    void refresh();
  };
  const go = (body: object, text: (changed: number) => string) => run(body, text).catch((e) => { set({ error: tr(errorText(e)) }); if (!ask) toast(tr(errorText(e)), { tone: 'error' }); });
  const trigger = (label: string) => function Trigger(toggle: () => void, open: boolean) {
    return <Button size="sm" variant="ghost" aria-haspopup="menu" aria-expanded={open} disabled={state.busy || n > MAX} onClick={toggle}>{label}<ChevronDown className="size-3" /></Button>;
  };
  const stage = (to: StageId) => (to === 'lost' || to === 'dnc' ? setAsk({ kind: to }) : go({ action: 'stage', stage: to }, (c) => tr('{0} moved to {1}.', num(c), tr(stageById[to].label))));
  return (
    <div className="pointer-events-none fixed inset-x-0 bottom-[calc(4.25rem+env(safe-area-inset-bottom))] z-20 flex justify-center px-4 md:pl-60">
      <div role="toolbar" aria-label={tr('Actions for selected leads')} className="pointer-events-auto flex max-w-full items-center gap-0.5 overflow-x-auto rounded-lg max-md:flex-wrap max-md:overflow-visible max-md:[&_button]:h-10 border border-line-strong bg-steel py-1 pl-3 pr-1 shadow-2xl shadow-black [&_button]:hover:bg-[#33333c]">
        <span className="tnum whitespace-nowrap pr-2 text-xs font-medium">{tr('{0} selected', num(n))}</span>
        {n < total && total <= MAX && <Button size="sm" variant="ghost" onClick={onSelectAll}>{tr('Select all {0}', num(total))}</Button>}
        <span className="mx-1 h-4 w-px shrink-0 bg-line-strong max-md:hidden" aria-hidden />
        {n > MAX ? <span className="px-2 text-xs text-warn">{tr('Select up to {0} at a time.', MAX)}</span> : (<>
            <RowMenu label={tr('Move to stage')} trigger={trigger(tr('Stage'))}>{(close) => STAGES.filter((s) => s.id !== 'won').map((s) => <MenuItem key={s.id} onClick={() => { close(); stage(s.id); }}><span className="size-1.5 rounded-full" style={{ background: s.color }} aria-hidden />{tr(s.label)}</MenuItem>)}</RowMenu>
            <RowMenu label={tr('Assign to')} trigger={trigger(tr('Assign'))}>{(close) => [{ id: '', name: tr('Nobody') }, ...members].map((m) => <MenuItem key={m.id} onClick={() => { close(); go({ action: 'assign', assigned_to: m.id || null }, (c) => (m.id ? tr('{0} assigned to {1}.', num(c), m.name) : tr('{0} unassigned.', num(c)))); }}>{m.name}</MenuItem>)}</RowMenu>
            <RowMenu label={tr('Tags')} trigger={trigger(tr('Tags'))}>{(close) => <><MenuItem onClick={() => { close(); setAsk({ kind: 'add_tags' }); }}>{tr('Add tags')}</MenuItem><MenuItem onClick={() => { close(); setAsk({ kind: 'remove_tags' }); }}>{tr('Remove tags')}</MenuItem></>}</RowMenu>
            <Button size="sm" variant="ghost" busy={state.busy && !ask} onClick={() => go({ action: 'rescore' }, (c) => tr('{0} scored again.', num(c)))}>{tr('Score again')}</Button>
            {can('leads.delete') && <Button size="sm" variant="ghost" className="text-bad hover:text-bad" onClick={() => setAsk({ kind: 'delete' })}>{tr('Delete')}</Button>}
          </>)}
        <button type="button" aria-label={tr('Clear selection')} onClick={onClear} className="ml-1 flex size-7 shrink-0 items-center justify-center rounded-md text-fg-3 hover:text-fg max-md:order-first max-md:-ml-2 max-md:w-10"><X className="size-3.5" /></button>
      </div>
      <div className="pointer-events-auto">
        {ask?.kind === 'lost' && <LostDialog title={tr('Mark {0} as lost', leads)} onCancel={() => setAsk(null)} onConfirm={(lost_reason) => run({ action: 'stage', stage: 'lost', lost_reason }, (c) => tr('{0} marked as lost.', num(c)))} />}
        {(ask?.kind === 'add_tags' || ask?.kind === 'remove_tags') && (<Dialog open size="sm" onClose={() => setAsk(null)} title={ask.kind === 'add_tags' ? tr('Add tags to {0}', leads) : tr('Remove tags from {0}', leads)} footer={<><Button onClick={() => setAsk(null)}>{tr('Cancel')}</Button><Button variant="primary" busy={state.busy} disabled={!tags.length} onClick={() => go({ action: ask.kind, tags }, (c) => tr('Tags changed on {0}.', num(c)))}>{ask.kind === 'add_tags' ? tr('Add tags') : tr('Remove tags')}</Button></>}>
            <TagInput autoFocus value={tags} onChange={setTags} />
            {state.error && <div className="mt-3"><ErrorNote>{tr(state.error)}</ErrorNote></div>}
          </Dialog>)}
        {(ask?.kind === 'delete' || ask?.kind === 'dnc') && (<Dialog open size="sm" onClose={() => setAsk(null)} title={ask.kind === 'delete' ? tr('Delete {0}?', leads) : tr('Mark {0} do not contact?', leads)}
            footer={<><Button onClick={() => setAsk(null)}>{tr('Cancel')}</Button><Button variant="danger" busy={state.busy} onClick={() => (ask.kind === 'delete' ? go({ action: 'delete' }, (c) => { onDone(); return tr('{0} deleted.', num(c)); }) : go({ action: 'stage', stage: 'dnc' }, (c) => tr('{0} marked do not contact.', num(c))))}>{ask.kind === 'delete' ? tr('Delete {0}', leads) : tr('Mark do not contact')}</Button></>}>
            <p className="text-sm text-fg-2">{ask.kind === 'delete' ? tr('Their history, deals, follow-ups, website tests, concepts and files are removed permanently.') : tr('Their phone numbers, emails and websites go on your do-not-contact list. Open follow-ups are cancelled and message drafts are discarded.')}</p>
            {state.error && <div className="mt-3"><ErrorNote>{tr(state.error)}</ErrorNote></div>}
          </Dialog>)}
      </div>
    </div>
  );
}
