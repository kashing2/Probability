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

const MAX = 500;
type Ask = { kind: 'add_tags' | 'remove_tags' | 'delete' | 'lost' | 'dnc' };

export function BulkBar({ ids, members, total, onSelectAll, onClear, onDone }: { ids: string[]; members: Member[]; total: number; onSelectAll: () => void; onClear: () => void; onDone: () => void }) {
  const { can } = useViewer();
  const [ask, setAsk] = useState<Ask | null>(null);
  const [tags, setTags] = useState<string[]>([]);
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const toast = useToast();
  const refresh = useRefresh();
  const n = ids.length;
  const leads = `${num(n)} ${n === 1 ? 'lead' : 'leads'}`;
  const run = async (body: object, text: (changed: number) => string) => {
    set({ busy: true });
    const r = await api<{ changed: number; skipped_dnc: number }>('/api/businesses/bulk', { body: { ids, ...body } });
    toast(`${r.changed ? text(r.changed) : 'Nothing needed to change.'}${r.skipped_dnc ? ` ${r.skipped_dnc} marked do not contact ${r.skipped_dnc === 1 ? 'was' : 'were'} left alone.` : ''}`);
    setAsk(null);
    setTags([]);
    set({});
    void refresh();
  };
  const go = (body: object, text: (changed: number) => string) => run(body, text).catch((e) => { set({ error: errorText(e) }); if (!ask) toast(errorText(e), { tone: 'error' }); });
  const trigger = (label: string) => function Trigger(toggle: () => void, open: boolean) { return <Button size="sm" variant="ghost" aria-haspopup="menu" aria-expanded={open} disabled={state.busy || n > MAX} onClick={toggle}>{label}<ChevronDown className="size-3" /></Button>; };
  const stage = (to: StageId) => (to === 'lost' || to === 'dnc' ? setAsk({ kind: to }) : go({ action: 'stage', stage: to }, (c) => `${num(c)} moved to ${stageById[to].label}.`));
  return (
    <div className="pointer-events-none fixed inset-x-0 bottom-17 z-20 flex justify-center px-4 md:pl-60">
      <div role="toolbar" aria-label="Actions for selected leads" className="pointer-events-auto flex max-w-full items-center gap-0.5 overflow-x-auto rounded-lg border border-line-strong bg-steel py-1 pl-3 pr-1 shadow-2xl shadow-black [&_button]:hover:bg-[#33333c]">
        <span className="tnum whitespace-nowrap pr-2 text-xs font-medium">{num(n)} selected</span>
        {n < total && total <= MAX && <Button size="sm" variant="ghost" onClick={onSelectAll}>Select all {num(total)}</Button>}
        <span className="mx-1 h-4 w-px shrink-0 bg-line-strong" aria-hidden />
        {n > MAX ? <span className="px-2 text-xs text-warn">Select up to {MAX} at a time.</span> : (
          <>
            <RowMenu label="Move to stage" trigger={trigger('Stage')}>{(close) => STAGES.filter((s) => s.id !== 'won').map((s) => <MenuItem key={s.id} onClick={() => { close(); stage(s.id); }}><span className="size-1.5 rounded-full" style={{ background: s.color }} aria-hidden />{s.label}</MenuItem>)}</RowMenu>
            <RowMenu label="Assign to" trigger={trigger('Assign')}>{(close) => [{ id: '', name: 'Nobody' }, ...members].map((m) => <MenuItem key={m.id} onClick={() => { close(); go({ action: 'assign', assigned_to: m.id || null }, (c) => (m.id ? `${num(c)} assigned to ${m.name}.` : `${num(c)} unassigned.`)); }}>{m.name}</MenuItem>)}</RowMenu>
            <RowMenu label="Tags" trigger={trigger('Tags')}>{(close) => <><MenuItem onClick={() => { close(); setAsk({ kind: 'add_tags' }); }}>Add tags</MenuItem><MenuItem onClick={() => { close(); setAsk({ kind: 'remove_tags' }); }}>Remove tags</MenuItem></>}</RowMenu>
            <Button size="sm" variant="ghost" busy={state.busy && !ask} onClick={() => go({ action: 'rescore' }, (c) => `${num(c)} scored again.`)}>Score again</Button>
            {can('leads.delete') && <Button size="sm" variant="ghost" className="text-bad hover:text-bad" onClick={() => setAsk({ kind: 'delete' })}>Delete</Button>}
          </>
        )}
        <button type="button" aria-label="Clear selection" onClick={onClear} className="ml-1 flex size-7 shrink-0 items-center justify-center rounded-md text-fg-3 hover:text-fg"><X className="size-3.5" /></button>
      </div>
      <div className="pointer-events-auto">
        {ask?.kind === 'lost' && <LostDialog title={`Mark ${leads} as lost`} onCancel={() => setAsk(null)} onConfirm={(lost_reason) => run({ action: 'stage', stage: 'lost', lost_reason }, (c) => `${num(c)} marked as lost.`)} />}
        {(ask?.kind === 'add_tags' || ask?.kind === 'remove_tags') && (
          <Dialog open size="sm" onClose={() => setAsk(null)} title={ask.kind === 'add_tags' ? `Add tags to ${leads}` : `Remove tags from ${leads}`} footer={<><Button onClick={() => setAsk(null)}>Cancel</Button><Button variant="primary" busy={state.busy} disabled={!tags.length} onClick={() => go({ action: ask.kind, tags }, (c) => `Tags changed on ${num(c)}.`)}>{ask.kind === 'add_tags' ? 'Add tags' : 'Remove tags'}</Button></>}>
            <TagInput autoFocus value={tags} onChange={setTags} />
            {state.error && <div className="mt-3"><ErrorNote>{state.error}</ErrorNote></div>}
          </Dialog>
        )}
        {(ask?.kind === 'delete' || ask?.kind === 'dnc') && (
          <Dialog open size="sm" onClose={() => setAsk(null)} title={ask.kind === 'delete' ? `Delete ${leads}?` : `Mark ${leads} do not contact?`}
            footer={<><Button onClick={() => setAsk(null)}>Cancel</Button><Button variant="danger" busy={state.busy} onClick={() => (ask.kind === 'delete' ? go({ action: 'delete' }, (c) => { onDone(); return `${num(c)} deleted.`; }) : go({ action: 'stage', stage: 'dnc' }, (c) => `${num(c)} marked do not contact.`))}>{ask.kind === 'delete' ? `Delete ${leads}` : 'Mark do not contact'}</Button></>}>
            <p className="text-sm text-fg-2">{ask.kind === 'delete' ? 'Their history, deals, follow-ups, website tests, concepts and files are removed permanently.' : 'Their phone numbers, emails and websites go on your do-not-contact list. Open follow-ups are cancelled and message drafts are discarded.'}</p>
            {state.error && <div className="mt-3"><ErrorNote>{state.error}</ErrorNote></div>}
          </Dialog>
        )}
      </div>
    </div>
  );
}
