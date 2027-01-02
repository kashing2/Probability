'use client';
import { ArrowRight, Bookmark, Check, ExternalLink, Info, MapPin, Search, Trash2 } from 'lucide-react';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import { api, errorText, qs, useApi } from '@/lib/client';
import type { DiscoveryItem, DiscoveryResult, ProviderInfo, SaveResult } from '@/lib/discovery';
import { num } from '@/lib/format';
import type { Criteria } from '@/lib/query';
import { industryById } from '@/lib/taxonomy';
import { Score } from '../lead';
import { useViewer } from '../shell';
import { Badge, Button, buttonClass, Checkbox, cx, Dialog, Empty, ErrorNote, Field, IconButton, Input, Menu, MenuItem, PageHeader, Select, Skeleton, useToast } from '../ui';
import { CriteriaBar } from './criteria-bar';
import { useTr } from '../i18n';

const EXAMPLES = ['Dental clinics in Kuala Lumpur without websites', 'Cari kedai dobi di Shah Alam yang tiada laman web', '寻找怡保网站过时的装修公司', 'Restaurants in Melaka that could benefit from online reservations'];
interface Saved { id: string; name: string; criteria: Criteria }

/** The sentence and source live in the address, so a search can be linked to and "Back" works. */
export function Discover() {
  const params = useSearchParams();
  return <DiscoverView key={params.toString()} q={params.get('q') ?? ''} source={params.get('source') ?? 'overture'} />;
}

function DiscoverView({ q, source }: { q: string; source: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const router = useRouter();
  const toast = useToast();
  const [text, setText] = useState(q);
  const [provider, setProvider] = useState(source);
  const [result, setResult] = useState<DiscoveryResult | null>(null);
  const [busy, setBusy] = useState<'search' | 'more' | 'save' | 'analyse' | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [skipped, setSkipped] = useState<SaveResult['skipped']>([]);
  const [naming, setNaming] = useState<string | null>(null);
  const providers = useApi<{ items: ProviderInfo[] }>('/api/discover/providers');
  const searches = useApi<{ items: Saved[] }>('/api/searches');
  const latest = useRef(0);

  const run = useCallback(async (body: { text?: string; criteria?: Criteria; provider: string }) => {
    const ticket = ++latest.current;
    setBusy('search'); setError(null); setPicked(new Set()); setSkipped([]);
    try {
      const r = await api<DiscoveryResult>('/api/discover', { body });
      if (ticket === latest.current) setResult(r);
    } catch (e) {
      if (ticket === latest.current) { setError(errorText(e)); setResult(null); }
    } finally {
      if (ticket === latest.current) setBusy(null);
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- opening a linked search starts a request
    if (q) void run({ text: q, provider: source });
  }, [q, source, run]);

  const submit = (t: string) => {
    if (!t.trim()) return;
    if (t.trim() === q && provider === source) void run({ text: q, provider });
    else router.push(`/discover${qs({ q: t.trim(), source: provider === 'overture' ? null : provider })}`);
  };
  const more = async () => {
    if (!result) return;
    setBusy('more');
    try {
      const r = await api<DiscoveryResult>('/api/discover', { body: { criteria: result.criteria, provider, offset: result.items.length } });
      const have = new Set(result.items.map((x) => x.id));
      setResult({ ...result, items: [...result.items, ...r.items.filter((x) => !have.has(x.id))] });
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(null);
  };
  const save = async (analyse: boolean) => {
    if (!result) return;
    setBusy(analyse ? 'analyse' : 'save');
    try {
      const r = await api<SaveResult>('/api/discover/save', { body: { provider, ids: [...picked] } });
      if (analyse && r.items.length) for (let k = 0; k < r.items.length; k += 50) await api('/api/analyses/bulk', { body: { businessIds: r.items.slice(k, k + 50).map((x) => x.id) } });
      const ids = new Map(r.items.map((x) => [x.listing, x.id]));
      setResult({ ...result, items: result.items.map((x) => ({ ...x, saved_as: ids.get(x.id) ?? x.saved_as })) });
      setPicked(new Set()); setSkipped(r.skipped);
      const parts = [r.created && tr('{0} saved', r.created), r.matched && tr('{0} already in your database', r.matched), analyse && r.items.length && tr('website checks queued')].filter(Boolean);
      if (parts.length) toast(`${parts.join(tr(', '))}${tr('.')}`, { action: { label: tr('View leads'), run: () => router.push('/leads?sort=recent') } });
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(null);
  };
  const saveSearch = async () => {
    if (!result || !naming?.trim()) return;
    try {
      await api('/api/searches', { body: { name: naming, criteria: result.criteria } });
      await searches.mutate();
      setNaming(null); toast(tr('Search saved. You can also use it in Automation.'));
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };

  const open = result?.items.filter((x) => !x.saved_as) ?? [];
  const info = providers.data?.items.find((p) => p.id === provider);
  return (
    <>
      <PageHeader title={tr('Discover')} description={tr('Describe the businesses you want in English, Bahasa Melayu or 中文. Results come from the data source you choose and are not saved until you say so.')}
        actions={!!searches.data?.items.length && (
          <Menu label={tr('Saved searches')} trigger={<span className={buttonClass()}><Bookmark className="size-3.5" />{tr('Saved searches')}</span>}>
            {(close) => searches.data!.items.map((s) => (
              <div key={s.id} className="flex items-center">
                <MenuItem onClick={() => { close(); setText(s.criteria.text || s.name); void run({ criteria: s.criteria, provider }); }}>{s.name}</MenuItem>
                {can('leads.write') && <IconButton label={tr('Delete {0}', s.name)} onClick={async () => { await api(`/api/searches/${s.id}`, { method: 'DELETE' }); void searches.mutate(); }}><Trash2 /></IconButton>}
              </div>
            ))}
          </Menu>
        )} />
      <form role="search" onSubmit={(e) => { e.preventDefault(); submit(text); }} className="flex flex-wrap gap-2 sm:flex-nowrap">
        <div className="relative min-w-0 flex-1 max-sm:basis-full">
          <Search className="pointer-events-none absolute left-3.5 top-1/2 size-4 -translate-y-1/2 text-fg-3" aria-hidden />
          <input aria-label={tr('Describe the businesses you want')} value={text} onChange={(e) => setText(e.target.value)} maxLength={300} placeholder={tr('Dental clinics in Kuala Lumpur without websites')} enterKeyHint="search"
            className="h-11 w-full rounded-lg border border-line-strong bg-graphite pl-10 pr-3 text-base placeholder:text-fg-3 focus:border-violet-hi focus:outline-none max-md:text-[16px]" />
        </div>
        <Select aria-label={tr('Data source')} value={provider} className="min-w-0 flex-1 sm:w-52 sm:flex-none [&_select]:h-11" onChange={(e) => { setProvider(e.target.value); if (result) void run({ criteria: result.criteria, provider: e.target.value }); }}>
          {(providers.data?.items ?? [{ id: 'overture', name: 'Open business listings', available: true }]).map((p) => <option key={p.id} value={p.id} disabled={!p.available}>{tr(p.name)}{p.available ? '' : tr(' (not set up)')}</option>)}
        </Select>
        <Button type="submit" variant="primary" busy={busy === 'search'} className="h-11 px-5">{tr('Search')}</Button>
      </form>

      {!result && !busy && !error && (<section className="mt-6" aria-label={tr('Examples')}>
          <h2 className="mb-2 text-sm text-fg-3">{tr('Try one of these')}</h2>
          <ul className="flex flex-col gap-px overflow-hidden rounded-lg border border-line">
            {EXAMPLES.map((x) => tr(x)).map((e) => (
              <li key={e}><button type="button" onClick={() => submit(e)} className="group flex min-h-11 w-full items-center justify-between gap-3 bg-graphite px-4 text-left text-sm text-fg-2 transition-colors hover:bg-slate hover:text-fg">{e}<ArrowRight className="size-4 shrink-0 text-fg-3 transition-transform group-hover:translate-x-0.5" aria-hidden /></button></li>
            ))}
          </ul>
          {info && <p className="mt-4 max-w-2xl text-sm text-fg-3">{tr(info.description)} {tr(info.detail)}.</p>}
        </section>)}
      {error && <div className="mt-5"><ErrorNote onRetry={() => submit(text)}>{tr(error)}</ErrorNote></div>}
      {busy === 'search' && !result && <div className="mt-5 flex flex-col gap-2"><Skeleton className="h-28" />{Array.from({ length: 6 }, (_, k) => <Skeleton key={k} className="h-14" />)}</div>}

      {result && (<div className={cx('mt-4 flex flex-col gap-4 transition-opacity', busy === 'search' && 'opacity-50')} aria-busy={busy === 'search'}>
          <CriteriaBar value={result.criteria} onChange={(criteria) => { setResult({ ...result, criteria }); void run({ criteria, provider }); }} />
          {!!result.notes.length && (<ul className="flex flex-col gap-1 text-sm text-fg-3">
              {result.notes.map((n) => <li key={n} className="flex gap-2"><Info className="mt-0.5 size-3.5 shrink-0" aria-hidden />{tr(n)}</li>)}
            </ul>)}
          {!!skipped.length && (<ErrorNote>{tr('{0} could not be saved: {1}{2}. {3}', skipped.length, skipped.slice(0, 3).map((s) => s.name).join(', '), skipped.length > 3 ? tr(' and others') : '', tr(skipped[0]!.reason))}</ErrorNote>)}
          <section aria-label={tr('Results')} className="panel">
            <header className="sticky top-0 z-20 flex min-h-12 flex-wrap items-center gap-x-4 gap-y-2 rounded-t-lg border-b border-line bg-graphite px-4 py-2 max-md:top-13">
              {can('leads.write') && !!open.length && (<Checkbox label={picked.size ? tr('{0} selected', picked.size) : tr('Select all new')} checked={!!open.length && picked.size === open.length} onChange={(e) => setPicked(e.target.checked ? new Set(open.map((x) => x.id)) : new Set())} />)}
              <p className="tnum text-sm text-fg-3" role="status">{result.total === null ? tr('{0} shown', result.items.length) : tr('{0} found, {1} shown', num(result.total), num(result.items.length))}</p>
              <div className="ml-auto flex flex-wrap gap-2">
                {picked.size ? (<>
                    <Button size="sm" busy={busy === 'save'} disabled={!!busy} onClick={() => save(false)}>{tr('Save {0}', picked.size)}</Button>
                    <Button size="sm" variant="primary" busy={busy === 'analyse'} disabled={!!busy} onClick={() => save(true)}>{tr('Save and check websites')}</Button>
                  </>) : can('leads.write') && <Button size="sm" variant="ghost" onClick={() => setNaming(result.criteria.text || '')}><Bookmark className="size-3.5" />{tr('Save this search')}</Button>}
              </div>
            </header>
            {result.items.length ? (<ul>
                {result.items.map((x) => (
                  <Row key={x.id} item={x} selectable={can('leads.write')} picked={picked.has(x.id)} onPick={(on) => setPicked((s) => { const n = new Set(s); if (on) n.add(x.id); else n.delete(x.id); return n; })} />
                ))}
              </ul>) : (<Empty title={tr('No businesses match')}>{tr('Widen the area, choose any web presence, or remove the name filter.')}</Empty>)}
            {result.total !== null && result.items.length < result.total && result.items.length > 0 && (<div className="flex justify-center border-t border-line p-3"><Button busy={busy === 'more'} onClick={more}>{tr('Show 50 more')}</Button></div>)}
            <footer className="border-t border-line px-4 py-2.5 text-xs text-fg-3">
              {tr.rich('Source: {0}, {1}. The score shown here uses the listing only. It rises or falls once the website is checked, and it is not a chance of purchase.', <a href={result.provider.policy.licenceUrl} target="_blank" rel="noreferrer" className="underline hover:text-fg">{result.provider.policy.attribution}</a>, result.provider.policy.licence)}
            </footer>
          </section>
        </div>)}
      <Dialog open={naming !== null} onClose={() => setNaming(null)} title={tr('Save this search')} size="sm" footer={<Button variant="primary" onClick={saveSearch} disabled={!naming?.trim()}>{tr('Save search')}</Button>}>
        <Field label={tr('Name')}>{(id) => <Input id={id} value={naming ?? ''} maxLength={120} autoFocus onChange={(e) => setNaming(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && saveSearch()} />}</Field>
      </Dialog>
    </>
  );
}

function Row({ item: x, selectable, picked, onPick }: { item: DiscoveryItem; selectable: boolean; picked: boolean; onPick: (on: boolean) => void }) {
  const tr = useTr();
  const label = x.industry ? industryById.get(x.industry)?.label.en : null;
  return (
    <li className={cx('grid grid-cols-[1.25rem_minmax(0,1fr)_auto] items-start gap-x-3 gap-y-1 border-b border-line px-4 py-2.5 last:border-b-0 md:grid-cols-[1.25rem_minmax(0,2.2fr)_minmax(0,1fr)_minmax(0,1.2fr)_8.5rem_6.5rem] md:items-center', picked && 'bg-violet-tint/50')}>
      {selectable && !x.saved_as ? <input type="checkbox" aria-label={tr('Select {0}', x.name)} checked={picked} onChange={(e) => onPick(e.target.checked)} className="mt-0.5 size-4 accent-violet" /> : <Check className={cx('mt-0.5 size-4', x.saved_as ? 'text-good' : 'invisible')} aria-hidden />}
      <div className="min-w-0">
        <p className="truncate text-sm font-medium" title={x.name}>{x.name}</p>
        <p className="flex items-center gap-1 truncate text-xs text-fg-3"><MapPin className="size-3 shrink-0" aria-hidden /><span className="truncate" title={x.address ?? undefined}>{x.address ? `${x.address}, ${tr.place(x)}` : tr.place(x)}</span></p>
      </div>
      <div className="order-last col-start-2 flex flex-wrap items-center gap-x-3 gap-y-1 md:order-none md:col-start-auto md:block">
        <span className="text-xs text-fg-2">{tr(label) || tr('Unclassified')}</span>
        {x.updated_at && <span className="block text-2xs text-fg-3" title={tr('When the source last changed this listing')}>{tr('Listed {0}', tr.ago(x.updated_at))}</span>}
      </div>
      <div className="order-last col-start-2 min-w-0 text-xs md:order-none md:col-start-auto">
        {x.website ? <a href={x.website} target="_blank" rel="noopener noreferrer nofollow" className="flex items-center gap-1 text-fg-2 hover:text-fg"><span className="truncate">{x.website.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '')}</span><ExternalLink className="size-3 shrink-0" aria-hidden /></a>
          : <Badge color="#71717a">{x.socials.length ? tr('Social page only') : tr('None listed')}</Badge>}
        <span className="tnum mt-0.5 block truncate text-fg-3">{x.phone ?? x.email ?? tr('No contact listed')}</span>
      </div>
      <div className="flex items-center md:justify-start"><Score value={x.score} confidence={x.score_confidence} /></div>
      <div className="order-last col-start-2 text-xs md:order-none md:col-start-auto md:text-right">
        {x.saved_as ? <Link href={`/leads/${x.saved_as}`} className="font-medium text-violet-soft hover:underline">{tr('Open lead')}</Link> : x.source_url ? <a href={x.source_url} target="_blank" rel="noopener noreferrer nofollow" className="text-fg-3 hover:text-fg hover:underline">{tr('View source')}</a> : null}
      </div>
    </li>
  );
}
