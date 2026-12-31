'use client';
import { Check, Search } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { api, errorText, qs, useApi } from '@/lib/client';
import { DIRECTIONS, suggestedDirection } from '@/lib/concepts/directions';
import { LANG_LABEL, LANGS, type DirectionId, type Lang } from '@/lib/concepts/schema';
import { place } from '@/lib/format';
import { industryById } from '@/lib/taxonomy';
import type { Business } from '@/lib/types';
import { useDebounced } from '../crm/hooks';
import { SampleBadge } from '../lead';
import { Button, cx, Dialog, ErrorNote, Input, Segmented, Skeleton, useToast } from '../ui';
import { Thumb, trialUrl } from './shared';

type Pick = { id: string; name: string };
type Found = Pick & Partial<globalThis.Pick<Business, 'industry' | 'city' | 'state' | 'district' | 'is_sample'>>;

/** Choose a business, then a direction from real renderings of that business, then create. */
export function NewConcept({ open, onClose, business }: { open: boolean; onClose: () => void; business?: Pick | null }) {
  const [picked, setPicked] = useState<Pick | null>(null);
  const [direction, setDirection] = useState<DirectionId | null>(null);
  const [lang, setLang] = useState<Lang>('en');
  const [busy, setBusy] = useState(false);
  const router = useRouter();
  const toast = useToast();
  const chosen = picked ?? business ?? null;
  const { data, error } = useApi<{ business: Business }>(open && chosen ? `/api/businesses/${chosen.id}` : null, { keepPreviousData: false });
  const industry = data?.business.industry;
  const suggested = data ? suggestedDirection(industry ?? null) : null;
  const current = direction ?? suggested;
  // The suggestion comes first, so the first thing people see is our best guess.
  const order = suggested ? [...DIRECTIONS].sort((a, b) => Number(b.id === suggested) - Number(a.id === suggested)) : [];
  const create = async () => {
    if (!chosen || !current) return;
    setBusy(true);
    try {
      const r = await api<{ id: string; note?: string }>('/api/concepts', { body: { businessId: chosen.id, direction: current, language: lang } });
      if (r.note) toast(r.note);
      router.push(`/studio/${r.id}`);
    } catch (e) {
      toast(errorText(e), { tone: 'error' });
      setBusy(false);
    }
  };
  return (
    <Dialog open={open} onClose={onClose} size="lg" title={chosen ? `New concept for ${data?.business.name ?? chosen.name}` : 'New concept'}
      footer={chosen && <><Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={busy} disabled={!current} onClick={create}>Generate website concept</Button></>}>
      {!chosen ? <BusinessSearch onPick={setPicked} /> : error ? <ErrorNote>{error.message}</ErrorNote> : (
        <div className="flex flex-col gap-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="text-sm text-fg-3">
              {data ? <>{data.business.is_sample && <><SampleBadge /> </>}{industry ? industryById.get(industry)?.label.en : 'Industry unknown'}, {place(data.business)}. </> : ''}
              {!business && <button type="button" className="text-violet-soft hover:underline" onClick={() => { setPicked(null); setDirection(null); }}>Choose another business</button>}
            </p>
            <Segmented<Lang> label="Language of the concept" value={lang} onChange={setLang} items={LANGS.map((l) => ({ id: l, label: LANG_LABEL[l] }))} />
          </div>
          <div role="radiogroup" aria-label="Visual direction" className="grid gap-3 sm:grid-cols-2">
            {!data ? Array.from({ length: 4 }, (_, k) => <Skeleton key={k} className="aspect-[16/11]" />) : order.map((d) => {
              const on = d.id === current;
              return (
                <label key={d.id} className={cx('group relative cursor-pointer overflow-hidden rounded-lg border transition-colors has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-violet-hi', on ? 'border-violet-hi' : 'border-line-strong hover:border-fg-3')}>
                  <input type="radio" name="direction" className="sr-only" checked={on} onChange={() => setDirection(d.id)} />
                  <Thumb src={trialUrl(chosen.id, d.id, lang)} title={`${d.label} direction`} />
                  {on && <span className="absolute right-2 top-2 flex size-6 items-center justify-center rounded-full bg-violet text-white"><Check className="size-3.5" aria-hidden /></span>}
                  <span className="block border-t border-line px-3 py-2.5">
                    <span className="flex items-baseline justify-between gap-3 text-sm font-medium">{d.label}{d.id === suggested && <span className="text-xs font-normal text-fg-3">Suggested for this trade</span>}</span>
                    <span className="mt-0.5 block text-xs leading-5 text-fg-3">{d.summary}</span>
                  </span>
                </label>
              );
            })}
          </div>
          <p className="text-xs leading-5 text-fg-3">Name, address, phone and opening hours come from the record. The rest is suggested wording for the trade, and the page says that it is an unofficial proposal.</p>
        </div>
      )}
    </Dialog>
  );
}

function BusinessSearch({ onPick }: { onPick: (b: Pick) => void }) {
  const [q, setQ] = useState('');
  const term = useDebounced(q.trim());
  const { data, error, isLoading } = useApi<{ items: Found[]; total: number }>(`/api/businesses${qs({ q: term, limit: 12 })}`);
  return (
    <div>
      <div className="relative">
        <Search className="pointer-events-none absolute left-2.5 top-1/2 size-4 -translate-y-1/2 text-fg-3" aria-hidden />
        <Input autoFocus value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search your lead database" aria-label="Search your lead database" className="pl-8" />
      </div>
      {error ? <div className="mt-3"><ErrorNote>{error.message}</ErrorNote></div> : !data ? <div className="mt-3 flex flex-col gap-2">{[0, 1, 2, 3].map((k) => <Skeleton key={k} className="h-12" />)}</div> : !data.items.length ? (
        <p className="py-10 text-center text-sm text-fg-3">{term ? `No lead matches "${term}".` : 'Your lead database is empty. Add a lead or save one from Discover first.'}</p>
      ) : (
        <ul className={cx('mt-3 divide-y divide-line rounded-lg border border-line', isLoading && 'opacity-60')}>
          {data.items.map((b) => (
            <li key={b.id}>
              <button type="button" onClick={() => onPick({ id: b.id, name: b.name })} className="flex w-full items-center justify-between gap-3 px-3 py-2.5 text-left transition-colors hover:bg-slate focus-visible:bg-slate">
                <span className="min-w-0"><span className="block truncate text-sm">{b.name}</span><span className="block truncate text-xs text-fg-3">{b.industry ? industryById.get(b.industry)?.label.en : 'Industry unknown'}, {place(b)}</span></span>
                {b.is_sample && <SampleBadge />}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
