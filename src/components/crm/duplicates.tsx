'use client';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { date, money, num, place } from '@/lib/format';
import type { DuplicatePair, DuplicateSide } from '@/server/duplicates';
import { industryById } from '@/lib/taxonomy';
import { SampleBadge, Score, SiteBadge, StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, cx, Dialog, Empty, ErrorNote, Skeleton, useToast } from '../ui';
import { useRefresh } from './hooks';
import { sourceLabel } from './labels';

const count = (n: number, one: string, many = `${one}s`) => (n ? `${n} ${n === 1 ? one : many}` : null);
const ROWS: { label: string; get: (b: DuplicateSide) => React.ReactNode; text: (b: DuplicateSide) => string }[] = [
  { label: 'Address', text: (b) => [b.address, b.postcode].filter(Boolean).join(', '), get: (b) => [b.address, b.postcode, place(b)].filter(Boolean).join(', ') },
  { label: 'Phone', text: (b) => b.phone ?? '', get: (b) => b.phone },
  { label: 'Website', text: (b) => b.website_domain ?? '', get: (b) => b.website_domain ?? <SiteBadge status={b.website_status} listed={false} /> },
  { label: 'Email', text: (b) => b.email ?? '', get: (b) => b.email },
  { label: 'Industry', text: (b) => b.industry ?? '', get: (b) => (b.industry ? industryById.get(b.industry)?.label.en : null) },
  { label: 'Stage', text: (b) => b.stage, get: (b) => <StageBadge stage={b.stage} /> },
  { label: 'Score', text: (b) => String(b.opportunity_score), get: (b) => <Score value={b.opportunity_score} confidence={b.score_confidence} /> },
  { label: 'Work so far', text: () => '', get: (b) => [count(b.activities, 'entry', 'entries'), count(b.deals, 'deal'), count(b.follow_ups, 'open follow-up'), count(b.analyses, 'website test'), b.open_value ? money(b.open_value) : null].filter(Boolean).join(', ') || 'Nothing logged' },
  { label: 'Source', text: () => '', get: (b) => `${b.sources.map(sourceLabel).join(', ')}, added ${date(b.discovered_at)}` }
];
/** The record with more work in it is the better one to keep. */
const weight = (b: DuplicateSide) => b.activities * 2 + b.deals * 4 + b.follow_ups * 2 + b.analyses + [b.phone, b.email, b.website_url, b.address].filter(Boolean).length;

export function DuplicatesDialog({ onClose }: { onClose: () => void }) {
  const { can } = useViewer();
  const { data, error, mutate, isValidating } = useApi<{ items: DuplicatePair[]; total: number }>('/api/duplicates?limit=20');
  const refresh = useRefresh();
  const toast = useToast();
  const [at, setAt] = useState(0);
  const [keep, setKeep] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);
  const pairs = data?.items ?? [];
  const p = pairs[Math.min(at, pairs.length - 1)];
  const chosen = p && (keep && [p.a_id, p.b_id].includes(keep) ? keep : weight(p.b) > weight(p.a) ? p.b_id : p.a_id);
  const act = async (action: 'merge' | 'branch' | 'distinct') => {
    if (!p) return;
    setBusy(action);
    try {
      await api('/api/duplicates', { body: { a_id: p.a_id, b_id: p.b_id, action, keep_id: action === 'merge' ? chosen : undefined } });
      toast({ merge: 'Records merged.', branch: 'Kept both as branches of one business.', distinct: 'Kept both as different businesses.' }[action]);
      setKeep(null);
      setAsking(false);
      await mutate();
      void refresh();
    } catch (e) {
      toast(errorText(e), { tone: 'error' });
    }
    setBusy(null);
  };
  const dnc = p && (p.a.do_not_contact || p.b.do_not_contact);
  const loser = p && (chosen === p.a_id ? p.b : p.a);
  return (
    <Dialog open size="lg" onClose={onClose} title={data?.total ? `Possible duplicates (${num(data.total)})` : 'Possible duplicates'}
      footer={p && can('leads.write') && (asking ? (
        <><p className="mr-auto min-w-0 self-center text-xs text-fg-2">“{loser!.name}” disappears from your list. Its history moves to the kept record. This cannot be undone.</p><Button onClick={() => setAsking(false)}>Back</Button><Button variant="primary" busy={busy === 'merge'} onClick={() => act('merge')}>Merge now</Button></>
      ) : (
        <><Button className="mr-auto" variant="ghost" disabled={pairs.length < 2 || !!busy} onClick={() => { setAt((at + 1) % pairs.length); setKeep(null); }}>Skip</Button><Button busy={busy === 'distinct'} disabled={!!busy} onClick={() => act('distinct')}>Different businesses</Button><Button busy={busy === 'branch'} disabled={!!busy} onClick={() => act('branch')}>Same company, other branch</Button><Button variant="primary" disabled={!!busy} onClick={() => setAsking(true)}>Merge</Button></>
      ))}>
      {error && !data ? <ErrorNote onRetry={() => mutate()}>{error.message}</ErrorNote>
        : !data ? <Skeleton className="h-64" />
          : !p ? <Empty title="No duplicates to review">When a new record looks like one you already have but it is not certain, the pair appears here.</Empty>
            : (
              <div className={cx('transition-opacity', isValidating && 'opacity-60')}>
                <p className="mb-3 text-sm text-fg-2">{p.reasons.length ? `Why they were paired: ${p.reasons.join(', ')}.` : 'These records were paired by similarity.'}{dnc && ' One of them is marked do not contact. Merging keeps that for the joined record.'}</p>
                <div role="radiogroup" aria-label="Record to keep" className="grid grid-cols-2 sm:grid-cols-[6.5rem_minmax(0,1fr)_minmax(0,1fr)]">
                  <span className="hidden self-end pb-2 text-xs text-fg-3 sm:block">Keep</span>
                  {[p.a, p.b].map((b) => (
                    <label key={b.id} className={cx('mx-1 flex cursor-pointer items-start gap-2 rounded-t-lg border border-b-0 p-2.5 transition-colors first-of-type:ml-0 last-of-type:mr-0', chosen === b.id ? 'border-violet-hi/70 bg-violet-tint/60' : 'border-line bg-coal hover:bg-slate')}>
                      <input type="radio" name="keep" checked={chosen === b.id} onChange={() => setKeep(b.id)} className="mt-1 size-3.5 shrink-0 accent-violet" />
                      <span className="min-w-0"><span className="block break-words text-sm font-medium leading-5">{b.name}</span>{b.is_sample && <SampleBadge />}<span className="block text-2xs text-fg-3">{chosen === b.id ? 'Kept when you merge' : 'Fills empty fields only'}</span></span>
                    </label>
                  ))}
                  {ROWS.map((r, i) => {
                    const differ = r.text(p.a) && r.text(p.b) && r.text(p.a) !== r.text(p.b);
                    return (
                      <div key={r.label} className="contents text-sm">
                        <span className="col-span-2 border-t border-line pt-1.5 text-2xs text-fg-3 sm:col-span-1 sm:py-2 sm:text-xs">{r.label}</span>
                        {[p.a, p.b].map((b) => <div key={b.id} className={cx('mx-1 min-w-0 break-words border-x px-2.5 py-1.5 first-of-type:ml-0 last-of-type:mr-0 sm:border-t sm:py-2', chosen === b.id ? 'border-x-violet-hi/70 bg-violet-tint/30' : 'border-x-line', i === ROWS.length - 1 && 'rounded-b-lg border-b', i === ROWS.length - 1 && chosen === b.id && 'border-b-violet-hi/70', differ ? 'text-fg' : 'text-fg-2')}>{r.get(b) || <span className="text-fg-3">Not known</span>}</div>)}
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
    </Dialog>
  );
}
