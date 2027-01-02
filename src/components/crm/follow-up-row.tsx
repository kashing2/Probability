'use client';
import Link from 'next/link';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { addDays, klDay, klTime } from '@/lib/dates';
import type { FollowUp } from '@/lib/types';
import { SampleBadge } from '../lead';
import { useViewer } from '../shell';
import { cx, MenuItem, useToast } from '../ui';
import { CompleteDialog, FollowUpDialog } from './follow-up-forms';
import { useMembers, useRefresh } from './hooks';
import { kindOf } from './labels';
import { Avatar } from './pickers';
import { RowMenu } from './popover';
import { useTr } from '../i18n';

export type FollowUpItem = FollowUp & { is_sample?: boolean; do_not_contact?: boolean; assignee_name?: string | null };

/** One follow-up: complete it, move it, change it or remove it without leaving the list. */
export function FollowUpRow({ item, showLead = true }: { item: FollowUpItem; showLead?: boolean }) {
  const tr = useTr();
  const { can } = useViewer();
  const members = useMembers();
  const refresh = useRefresh();
  const toast = useToast();
  const [open, setOpen] = useState<'edit' | 'complete' | null>(null);
  // Taken once per mount: a list that is on screen does not need to turn red to the second.
  const [now] = useState(() => Date.now());
  const { icon: Icon, label } = kindOf(item.kind);
  const done = !!item.done_at;
  const late = !done && Date.parse(item.due_at) < now;
  const write = can('leads.write');
  const act = async (run: () => Promise<unknown>, text: string, undo?: () => Promise<unknown>) => {
    try {
      await run();
      toast(text, undo && { action: { label: tr('Undo'), run: () => void undo().then(() => refresh(item.business_id)).catch((e) => toast(tr(errorText(e)), { tone: 'error' })) } });
      void refresh(item.business_id);
    } catch (e) {
      toast(tr(errorText(e)), { tone: 'error' });
    }
  };
  const patch = (body: object) => api(`/api/follow-ups/${item.id}`, { method: 'PATCH', body });
  const postpone = (days: number) => act(() => patch({ due_at: new Date(Date.parse(`${addDays(klDay(), days)}T${klTime(item.due_at)}:00+08:00`)).toISOString() }), tr('Follow-up moved.'), () => patch({ due_at: item.due_at }));
  return (
    <li className="group flex items-start gap-3 px-3 py-2.5 transition-colors hover:bg-[#16161a] sm:px-4">
      <button type="button" disabled={!write} aria-label={done ? tr('Reopen {0}', item.title) : tr('Complete {0}', item.title)} title={done ? tr('Reopen') : tr('Complete')}
        onClick={() => (done ? act(() => patch({ done: false }), tr('Follow-up reopened.')) : setOpen('complete'))}
        className={cx('relative mt-0.5 flex size-4.5 shrink-0 items-center justify-center rounded-full border transition-colors before:absolute before:-inset-2.5 disabled:cursor-default', done ? 'border-good bg-good text-ink' : late ? 'border-bad/70 hover:bg-bad/25' : 'border-[#5a5a66] hover:border-fg hover:bg-steel')}>
        <svg viewBox="0 0 12 12" className={cx('size-2.5', done ? '' : 'opacity-0 transition-opacity group-hover:opacity-40')} fill="none" stroke="currentColor" strokeWidth="2" aria-hidden><path d="M2 6.5 4.8 9 10 3.5" /></svg>
      </button>
      <div className="min-w-0 flex-1">
        <p className={cx('text-sm leading-5', done && 'text-fg-3 line-through decoration-fg-3/50')}>{item.title}</p>
        <p className="mt-0.5 flex min-w-0 flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-fg-3">
          <span className="inline-flex items-center gap-1"><Icon className="size-3" aria-hidden />{tr(label)}</span>
          {showLead && <Link href={`/leads/${item.business_id}`} className="min-w-0 truncate text-fg-2 hover:text-fg hover:underline">{item.business_name}</Link>}
          {item.is_sample && <SampleBadge />}
          {done && item.outcome && <span>{tr(item.outcome)}</span>}
        </p>
      </div>
      <time dateTime={item.due_at} title={`${tr.date(item.due_at)}, ${klTime(item.due_at)}`} className={cx('tnum shrink-0 text-right text-xs leading-5', late ? 'text-bad' : 'text-fg-2')}>
        {done ? tr.relativeDay(item.done_at!) : tr.relativeDay(item.due_at)}
        {!done && <span className={cx('block text-2xs', late ? 'text-bad' : 'text-fg-3')}>{klTime(item.due_at)}</span>}
      </time>
      {members.length > 1 && <Avatar name={members.find((m) => m.id === item.assigned_to)?.name} className="mt-0.5" />}
      {write && (<RowMenu label={tr('Actions for {0}', item.title)} className="-my-1 -mr-2">
          {(close) => (
            <>
              {!done && ([[tr('Move to tomorrow'), 1], [tr('Move to 3 days from now'), 3], [tr('Move to next week'), 7]] as const).map(([t, n]) => <MenuItem key={n} onClick={() => { close(); void postpone(n); }}>{t}</MenuItem>)}
              {!done && <MenuItem onClick={() => { close(); setOpen('edit'); }}>{tr('Change details')}</MenuItem>}
              {done && <MenuItem onClick={() => { close(); void act(() => patch({ done: false }), tr('Follow-up reopened.')); }}>{tr('Reopen')}</MenuItem>}
              <MenuItem danger onClick={() => { close(); void act(() => api(`/api/follow-ups/${item.id}`, { method: 'DELETE' }), tr('Follow-up deleted.')); }}>{tr('Delete')}</MenuItem>
            </>
          )}
        </RowMenu>)}
      {open === 'edit' && <FollowUpDialog businessId={item.business_id} businessName={item.business_name ?? ''} editing={item} onClose={() => setOpen(null)} />}
      {open === 'complete' && <CompleteDialog item={item} onClose={() => setOpen(null)} />}
    </li>
  );
}
