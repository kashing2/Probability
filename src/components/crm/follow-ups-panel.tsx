'use client';
import { Plus } from 'lucide-react';
import { useState } from 'react';
import { useApi } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, ErrorNote, Panel, Skeleton } from '../ui';
import { FollowUpDialog } from './follow-up-forms';
import { FollowUpRow, type FollowUpItem } from './follow-up-row';

export function FollowUpsPanel({ businessId, businessName }: { businessId: string; businessName: string }) {
  const { can } = useViewer();
  const [adding, setAdding] = useState(false);
  const [history, setHistory] = useState(false);
  const { data, error, mutate } = useApi<{ items: FollowUpItem[] }>(`/api/follow-ups?business_id=${businessId}`);
  const open = data?.items.filter((f) => !f.done_at) ?? [];
  const done = (data?.items.filter((f) => f.done_at) ?? []).reverse();
  return (
    <Panel title="Follow-ups" bodyClass="" action={can('leads.write') && <Button size="sm" onClick={() => setAdding(true)}><Plus className="size-3.5" />Schedule</Button>}>
      {error && !data ? <div className="p-3"><ErrorNote onRetry={() => mutate()}>{error.message}</ErrorNote></div>
        : !data ? <div className="flex flex-col gap-2 p-4"><Skeleton className="h-8" /><Skeleton className="h-8" /></div>
          : !open.length ? <p className="px-4 py-5 text-sm text-fg-3">No next step is scheduled.</p>
            : <ul className="divide-y divide-line">{open.map((f) => <FollowUpRow key={f.id} item={f} showLead={false} />)}</ul>}
      {done.length > 0 && (
        <div className="border-t border-line">
          <button type="button" aria-expanded={history} onClick={() => setHistory(!history)} className="flex h-9 w-full items-center px-4 text-left text-xs text-fg-3 hover:text-fg">{history ? 'Hide' : 'Show'} {done.length} completed</button>
          {history && <ul className="divide-y divide-line border-t border-line">{done.map((f) => <FollowUpRow key={f.id} item={f} showLead={false} />)}</ul>}
        </div>
      )}
      {adding && <FollowUpDialog businessId={businessId} businessName={businessName} onClose={() => setAdding(false)} />}
    </Panel>
  );
}
