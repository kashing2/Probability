'use client';
import { useState } from 'react';
import { useApi } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, Empty, ErrorNote, Panel, Skeleton } from '../ui';
import { ConceptCard } from './concept-card';
import { NewConcept } from './new-concept';
import type { ConceptItem } from './shared';
import { useTr } from '../i18n';

/** Website concepts of one lead, on its profile page. */
export function ConceptsPanel({ businessId, businessName }: { businessId: string; businessName: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const [open, setOpen] = useState(false);
  const { data, error, mutate } = useApi<{ items: ConceptItem[] }>(`/api/concepts?business=${businessId}`);
  const add = can('leads.write') && <Button variant={data?.items.length ? 'secondary' : 'primary'} size={data?.items.length ? 'sm' : 'md'} onClick={() => setOpen(true)}>{tr('Generate website concept')}</Button>;
  return (
    <Panel title={tr('Website concepts')} action={!!data?.items.length && add} bodyClass={data && !data.items.length ? '' : 'p-4'}>
      {error && !data ? <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote>
        : !data ? <div className="grid gap-3 sm:grid-cols-2"><Skeleton className="aspect-[4/3]" /><Skeleton className="aspect-[4/3]" /></div>
          : !data.items.length ? <Empty title={tr('No concept yet')} action={add}>{tr('Show the owner what a website could look like. You choose a visual direction, edit the text and share a private link.')}</Empty>
            : <div className="grid gap-3 sm:grid-cols-2">{data.items.map((c) => <ConceptCard key={c.id} c={c} showBusiness={false} />)}</div>}
      <NewConcept open={open} onClose={() => setOpen(false)} business={{ id: businessId, name: businessName }} />
    </Panel>
  );
}
