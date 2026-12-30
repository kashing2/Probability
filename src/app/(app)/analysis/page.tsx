'use client';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { hostLabel, isActive, Progress, qualityColor, ResultBadge, SCORE_AREAS, type AnalysisSummary } from '@/components/analysis/shared';
import { SampleBadge } from '@/components/lead';
import { useViewer } from '@/components/shell';
import { Button, Empty, ErrorNote, Field, Input, PageHeader, Panel, Select, Skeleton, useToast } from '@/components/ui';
import { api, errorText, qs, useApi } from '@/lib/client';
import { ago, num } from '@/lib/format';

type Item = AnalysisSummary & { business_name: string; is_sample: boolean; thumb: string | null };
const PAGE = 25;
const FILTERS = [['', 'All results'], ['active', 'Waiting or running'], ['verified', 'Tested'], ['unavailable', 'Unavailable'], ['inaccessible', 'Inaccessible'], ['unknown', 'Could not be tested'], ['failed', 'Test failed']] as const;

function QuickTest() {
  const router = useRouter();
  const toast = useToast();
  const [url, setUrl] = useState('');
  const [name, setName] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const r = await api<{ analysisId: string | null; matched: boolean }>('/api/analyses', { body: { url, name } });
      if (r.matched) toast('This business was already in your leads. The test was added to it.');
      router.push(r.analysisId ? `/analysis/${r.analysisId}` : '/analysis');
    } catch (x) {
      setError(errorText(x));
      setBusy(false);
    }
  };
  return (
    <form onSubmit={submit} className="panel mb-6 p-4">
      <div className="grid items-start gap-3 md:grid-cols-[1fr_1fr_auto]">
        <Field label="Website address">{(id) => <Input id={id} required value={url} onChange={(e) => setUrl(e.target.value)} placeholder="klinikabc.com.my" inputMode="url" autoCapitalize="none" autoCorrect="off" spellCheck={false} />}</Field>
        <Field label="Business name">{(id) => <Input id={id} required value={name} onChange={(e) => setName(e.target.value)} placeholder="Klinik ABC" />}</Field>
        <Button type="submit" variant="primary" busy={busy} className="md:mt-[1.375rem]">Analyse website</Button>
      </div>
      {error ? <p role="alert" className="mt-3 text-sm text-bad">{error}</p> : <p className="mt-3 text-xs text-fg-3">Opens the public home page once per screen size, like an ordinary visitor, and saves the business as a lead.</p>}
    </form>
  );
}

function Row({ a }: { a: Item }) {
  return (
    <li>
      <Link href={`/analysis/${a.id}`} className="grid grid-cols-[5.5rem_minmax(0,1fr)_auto] items-center gap-x-4 px-3 py-2.5 transition-colors hover:bg-slate md:grid-cols-[6.5rem_minmax(0,1.2fr)_minmax(0,1.4fr)_3rem_4.5rem]">
        {a.thumb ? <img src={`/api/files/${a.thumb}`} alt="" loading="lazy" className="aspect-[16/10] w-full rounded border border-line object-cover object-top" /> : <span className="aspect-[16/10] w-full rounded border border-line bg-coal" />}
        <span className="min-w-0">
          <span className="flex min-w-0 items-center gap-2"><span className="truncate text-sm font-medium">{a.business_name}</span>{a.is_sample && <SampleBadge />}</span>
          <span className="block truncate text-xs text-fg-3">{hostLabel(a.final_url ?? a.url)}</span>
          <span className="mt-1 block md:hidden">{isActive(a) ? <Progress job={a.job} /> : <ResultBadge a={a} />}</span>
        </span>
        <span className="hidden min-w-0 md:block">
          {isActive(a) ? <Progress job={a.job} className="max-w-64" /> : a.site_status === 'verified' && a.status === 'done' ? (
            <span className="grid max-w-sm grid-cols-6 gap-2">
              {SCORE_AREAS.map((s) => {
                const v = a.scores[s.id] ?? null;
                return (
                  <span key={s.id} title={`${s.label}: ${v ?? 'not measured'}`} className="min-w-0">
                    <span className="tnum block text-xs text-fg-2"><span className="sr-only">{s.label} </span>{v ?? 'n/a'}</span>
                    <span className="mt-1 block h-1 overflow-hidden rounded-full bg-steel">{v !== null && <span className="block h-full rounded-full" style={{ width: `${v}%`, background: qualityColor(v) }} />}</span>
                  </span>
                );
              })}
            </span>
          ) : <span className="flex min-w-0 items-center gap-2"><ResultBadge a={a} /><span className="truncate text-xs text-fg-3">{a.status === 'failed' ? a.error : a.explanation}</span></span>}
        </span>
        <span className="tnum text-right text-base font-semibold" style={a.scores.overall != null ? { color: qualityColor(a.scores.overall) } : undefined}>{a.scores.overall != null && <><span className="sr-only">Overall </span>{a.scores.overall}</>}</span>
        <span className="hidden text-right text-xs text-fg-3 md:block">{ago(a.finished_at ?? a.created_at)}</span>
      </Link>
    </li>
  );
}

export default function AnalysisListPage() {
  const { can } = useViewer();
  const [status, setStatus] = useState('');
  const [offset, setOffset] = useState(0);
  const { data, error, mutate } = useApi<{ items: Item[]; total: number }>(`/api/analyses${qs({ status, limit: PAGE, offset: offset || undefined })}`, { refreshInterval: (d) => (d?.items.some(isActive) ? 2000 : 0) });
  return (
    <>
      <PageHeader title="Website Analysis" description="See how a business’s public website works on a computer, tablet and phone, with evidence for every finding." />
      {can('leads.write') && <QuickTest />}
      <Panel bodyClass="" title={data ? `${num(data.total)} ${data.total === 1 ? 'analysis' : 'analyses'}` : 'Analyses'} action={<Select aria-label="Show" value={status} onChange={(e) => { setStatus(e.target.value); setOffset(0); }} className="!w-44">{FILTERS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</Select>}>
        {error && !data ? <div className="p-4"><ErrorNote onRetry={() => mutate()}>{errorText(error)}</ErrorNote></div>
          : !data ? <div className="grid gap-3 p-3" role="status" aria-label="Loading">{[0, 1, 2].map((i) => <Skeleton key={i} className="h-16" />)}</div>
          : !data.items.length ? <Empty title={status ? 'Nothing matches this filter' : 'No websites tested yet'}>{status ? 'Choose another result type to see more.' : 'Enter an address above, or run a test from any lead that has a website.'}</Empty>
          : (
            <>
              <div aria-hidden className="hidden gap-x-4 border-b border-line bg-coal px-3 py-1.5 text-2xs text-fg-3 md:grid md:grid-cols-[6.5rem_minmax(0,1.2fr)_minmax(0,1.4fr)_3rem_4.5rem]">
                <span /><span>Website</span>
                <span className="grid max-w-sm grid-cols-6 gap-2">{SCORE_AREAS.map((s) => <span key={s.id} className="truncate" title={s.label}>{s.short}</span>)}</span>
                <span className="text-right">Overall</span><span className="text-right">Tested</span>
              </div>
              <ul className="divide-y divide-line">{data.items.map((a) => <Row key={a.id} a={a} />)}</ul>
            </>
          )}
        {data && (offset > 0 || data.total > offset + PAGE) && (
          <div className="flex items-center justify-between gap-3 border-t border-line p-3 text-xs text-fg-3">
            <span className="tnum">{data.items.length ? `${num(offset + 1)} to ${num(offset + data.items.length)} of ${num(data.total)}` : 'No more results'}</span>
            <span className="flex gap-2"><Button size="sm" disabled={!offset} onClick={() => setOffset((o) => Math.max(0, o - PAGE))}>Newer</Button><Button size="sm" disabled={data.total <= offset + PAGE} onClick={() => setOffset((o) => o + PAGE)}>Older</Button></span>
          </div>
        )}
      </Panel>
    </>
  );
}
