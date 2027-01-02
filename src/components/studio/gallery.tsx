'use client';
import { Plus, Search } from 'lucide-react';
import { useRouter, useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { qs, useApi } from '@/lib/client';
import { useDebounced } from '../crm/hooks';
import { useViewer } from '../shell';
import { Button, cx, Empty, ErrorNote, Input, PageHeader, Skeleton } from '../ui';
import { ConceptCard } from './concept-card';
import { NewConcept } from './new-concept';
import type { ConceptItem } from './shared';
import { useTr } from '../i18n';

const PAGE = 24;
export function Gallery() {
  const tr = useTr();
  const router = useRouter();
  const preset = useSearchParams().get('business');
  const { can } = useViewer();
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState('');
  const [limit, setLimit] = useState(PAGE);
  const term = useDebounced(q.trim());
  const { data, error, mutate, isLoading } = useApi<{ items: ConceptItem[]; total: number }>(`/api/concepts${qs({ q: term, limit })}`);
  const write = can('leads.write');
  const close = () => {
    setOpen(false);
    if (preset) router.replace('/studio');
  };
  const add = write && <Button variant="primary" onClick={() => setOpen(true)}><Plus className="size-4" />{tr('New concept')}</Button>;
  return (
    <>
      <PageHeader title={tr('Demo Studio')} description={tr('Website concepts to show a business owner. Private until you share a link.')} actions={add} />
      {(term || !!data?.total) && (<div className="relative mb-4 max-w-xs">
          <Search className="pointer-events-none absolute left-2.5 top-1/2 size-4 -translate-y-1/2 text-fg-3" aria-hidden />
          <Input value={q} onChange={(e) => setQ(e.target.value)} placeholder={tr('Search concepts')} aria-label={tr('Search concepts')} className="pl-8" />
        </div>)}
      {error && !data ? <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote>
        : !data ? <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">{Array.from({ length: 6 }, (_, k) => <Skeleton key={k} className="aspect-[4/3]" />)}</div>
          : !data.items.length ? <div className="panel">{term ? <Empty title={tr('No concept matches')}>{tr('Try part of the business name.')}</Empty> : <Empty title={tr('No concepts yet')} action={add}>{tr('Pick a business from your lead database and choose one of six visual directions. The concept uses the facts in the record and marks what the owner still has to confirm.')}</Empty>}</div>
            : (<>
                <div className={cx('grid gap-4 transition-opacity sm:grid-cols-2 xl:grid-cols-3', isLoading && 'opacity-60')}>{data.items.map((c) => <ConceptCard key={c.id} c={c} />)}</div>
                {data.total > data.items.length && limit < 100 && <div className="mt-5 text-center"><Button onClick={() => setLimit((n) => Math.min(100, n + PAGE))}>{tr('Show more')}</Button></div>}
              </>)}
      <NewConcept key={preset ?? 'new'} open={write && (open || !!preset)} onClose={close} business={preset ? { id: preset, name: tr('this business') } : null} />
    </>
  );
}
