'use client';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { num } from '@/lib/format';
import type { DuplicatePair, DuplicateSide } from '@/server/duplicates';
import { industryById } from '@/lib/taxonomy';
import { SampleBadge, Score, SiteBadge, StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, cx, Dialog, Empty, ErrorNote, Skeleton, useToast } from '../ui';
import { useRefresh } from './hooks';
import { sourceLabel } from './labels';
import { useTr, type RichTr } from '../i18n';

const count = (tr: RichTr, n: number, one: string, many = `${one}s`) => (n ? tr(`{0} ${n === 1 ? one : many}`, n) : null);
const ROWS: { label: string; get: (b: DuplicateSide, tr: RichTr) => React.ReactNode; text: (b: DuplicateSide) => string }[] = [
  { label: 'Address', text: (b) => [b.address, b.postcode].filter(Boolean).join(', '), get: (b, tr) => [b.address, b.postcode, tr.place(b)].filter(Boolean).join(tr(', ')) },
  { label: 'Phone', text: (b) => b.phone ?? '', get: (b) => b.phone },
  { label: 'Website', text: (b) => b.website_domain ?? '', get: (b) => b.website_domain ?? <SiteBadge status={b.website_status} listed={false} /> },
  { label: 'Email', text: (b) => b.email ?? '', get: (b) => b.email },
  { label: 'Industry', text: (b) => b.industry ?? '', get: (b, tr) => (b.industry ? tr(industryById.get(b.industry)?.label.en) : null) },
  { label: 'Stage', text: (b) => b.stage, get: (b) => <StageBadge stage={b.stage} /> },
  { label: 'Score', text: (b) => String(b.opportunity_score), get: (b) => <Score value={b.opportunity_score} confidence={b.score_confidence} /> },
  { label: 'Work so far', text: () => '', get: (b, tr) => tr.list([count(tr, b.activities, 'entry', 'entries'), count(tr, b.deals, 'deal'), count(tr, b.follow_ups, 'open follow-up'), count(tr, b.analyses, 'website test'), b.open_value ? tr.money(b.open_value) : null]) || tr('Nothing logged') },
  { label: 'Source', text: () => '', get: (b, tr) => tr('{0}, added {1}', tr.list(b.sources.map(sourceLabel)), tr.date(b.discovered_at)) }
];
/** The record with more work in it is the better one to keep. */
const weight = (b: DuplicateSide) => b.activities * 2 + b.deals * 4 + b.follow_ups * 2 + b.analyses + [b.phone, b.email, b.website_url, b.address].filter(Boolean).length;

export function DuplicatesDialog({ onClose }: { onClose: () => void }) {
  const tr = useTr();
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
      toast(tr({ merge: 'Records merged.', branch: 'Kept both as branches of one business.', distinct: 'Kept both as different businesses.' }[action]));
      setKeep(null);
      setAsking(false);
      await mutate();
      void refresh();
    } catch (e) {
      toast(tr(errorText(e)), { tone: 'error' });
    }
    setBusy(null);
  };
  const dnc = p && (p.a.do_not_contact || p.b.do_not_contact);
  const loser = p && (chosen === p.a_id ? p.b : p.a);
  return (
    <Dialog open size="lg" onClose={onClose} title={data?.total ? tr('Possible duplicates ({0})', num(data.total)) : tr('Possible duplicates')}
      footer={p && can('leads.write') && (asking ? (
        <><p className="mr-auto min-w-0 self-center text-xs text-fg-2">{tr('“{0}” disappears from your list. Its history moves to the kept record. This cannot be undone.', loser!.name)}</p><Button onClick={() => setAsking(false)}>{tr('Back')}</Button><Button variant="primary" busy={busy === 'merge'} onClick={() => act('merge')}>{tr('Merge now')}</Button></>
      ) : (
        <><Button className="mr-auto" variant="ghost" disabled={pairs.length < 2 || !!busy} onClick={() => { setAt((at + 1) % pairs.length); setKeep(null); }}>{tr('Skip')}</Button><Button busy={busy === 'distinct'} disabled={!!busy} onClick={() => act('distinct')}>{tr('Different businesses')}</Button><Button busy={busy === 'branch'} disabled={!!busy} onClick={() => act('branch')}>{tr('Same company, other branch')}</Button><Button variant="primary" disabled={!!busy} onClick={() => setAsking(true)}>{tr('Merge')}</Button></>
      ))}>
      {error && !data ? <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote>
        : !data ? <Skeleton className="h-64" />
          : !p ? <Empty title={tr('No duplicates to review')}>{tr('When a new record looks like one you already have but it is not certain, the pair appears here.')}</Empty>
            : (<div className={cx('transition-opacity', isValidating && 'opacity-60')}>
                <p className="mb-3 text-sm text-fg-2">{p.reasons.length ? tr('Why they were paired: {0}.', tr.list(p.reasons)) : tr('These records were paired by similarity.')}{dnc && tr(' One of them is marked do not contact. Merging keeps that for the joined record.')}</p>
                <div role="radiogroup" aria-label={tr('Record to keep')} className="grid grid-cols-2 sm:grid-cols-[6.5rem_minmax(0,1fr)_minmax(0,1fr)]">
                  <span className="hidden self-end pb-2 text-xs text-fg-3 sm:block">{tr('Keep')}</span>
                  {[p.a, p.b].map((b) => (
                    <label key={b.id} className={cx('mx-1 flex cursor-pointer items-start gap-2 rounded-t-lg border border-b-0 p-2.5 transition-colors first-of-type:ml-0 last-of-type:mr-0', chosen === b.id ? 'border-violet-hi/70 bg-violet-tint/60' : 'border-line bg-coal hover:bg-slate')}>
                      <input type="radio" name="keep" checked={chosen === b.id} onChange={() => setKeep(b.id)} className="mt-1 size-3.5 shrink-0 accent-violet" />
                      <span className="min-w-0"><span className="block break-words text-sm font-medium leading-5">{b.name}</span>{b.is_sample && <SampleBadge />}<span className="block text-2xs text-fg-3">{chosen === b.id ? tr('Kept when you merge') : tr('Fills empty fields only')}</span></span>
                    </label>
                  ))}
                  {ROWS.map((r, i) => {
                    const differ = r.text(p.a) && r.text(p.b) && r.text(p.a) !== r.text(p.b);
                    return (
                      <div key={r.label} className="contents text-sm">
                        <span className="col-span-2 border-t border-line pt-1.5 text-2xs text-fg-3 sm:col-span-1 sm:py-2 sm:text-xs">{tr(r.label)}</span>
                        {[p.a, p.b].map((b) => <div key={b.id} className={cx('mx-1 min-w-0 break-words border-x px-2.5 py-1.5 first-of-type:ml-0 last-of-type:mr-0 sm:border-t sm:py-2', chosen === b.id ? 'border-x-violet-hi/70 bg-violet-tint/30' : 'border-x-line', i === ROWS.length - 1 && 'rounded-b-lg border-b', i === ROWS.length - 1 && chosen === b.id && 'border-b-violet-hi/70', differ ? 'text-fg' : 'text-fg-2')}>{r.get(b, tr) || <span className="text-fg-3">{tr('Not known')}</span>}</div>)}
                      </div>
                    );
                  })}
                </div>
              </div>)}
    </Dialog>
  );
}
