'use client';
import { ExternalLink } from 'lucide-react';
import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { useSWRConfig } from 'swr';
import { AREAS, type Area, type Finding } from '@/lib/intel';
import { api, errorText, useApi } from '@/lib/client';
import { dateTime } from '@/lib/format';
import type { ViewportMetrics } from '@/server/analyzer/types';
import { Button, cx, ErrorNote, Input, Panel, Segmented, Select, Skeleton, useToast } from '../ui';
import { Screens } from './screens';
import { AREA_LABEL, hostLabel, isActive, Progress, qualityColor, ResultBadge, SCORE_AREAS, type AnalysisDetail, type AnalysisHistory, type AnalysisSummary } from './shared';

const POLL = 1500;
const STATUS: Record<Finding['status'], { label: string; color: string; order: number }> = {
  fail: { label: 'Problem', color: 'var(--color-bad)', order: 0 }, warn: { label: 'Improve', color: 'var(--color-warn)', order: 1 }, unknown: { label: 'Not known', color: '#5c5c66', order: 2 },
  pass: { label: 'Good', color: 'var(--color-good)', order: 3 }, info: { label: 'Note', color: '#5c5c66', order: 4 }
};

function Scores({ scores, maturity }: { scores: AnalysisSummary['scores']; maturity: number | null | undefined }) {
  const total = scores.overall ?? null;
  return (
    <div>
      <div className="mb-4 flex items-baseline gap-2">
        <span className="tnum text-3xl font-semibold leading-none" style={{ color: total === null ? undefined : qualityColor(total) }}>{total ?? 'n/a'}</span>
        <span className="text-sm text-fg-3">website quality, of 100</span>
      </div>
      <dl className="grid gap-2.5 @3xl:gap-4">
        {SCORE_AREAS.map(({ id, label }) => {
          const v = scores[id] ?? null;
          return (
            <div key={id} className="grid grid-cols-[7.5rem_1fr_2rem] items-center gap-3 text-sm">
              <dt className="truncate text-fg-2">{label}</dt>
              <dd className="contents">
                <span className="h-1.5 overflow-hidden rounded-full bg-steel" aria-hidden>{v !== null && <span className="block h-full rounded-full" style={{ width: `${Math.max(v, 2)}%`, background: qualityColor(v) }} />}</span>
                <span className={cx('tnum text-right', v === null && 'text-fg-3')} title={v === null ? 'Not enough was measured' : undefined}>{v ?? 'n/a'}</span>
              </dd>
            </div>
          );
        })}
      </dl>
      {maturity != null && <p className="mt-4 border-t border-line pt-3 text-xs text-fg-3">Digital maturity <span className="tnum text-fg">{maturity}</span> of 100: how complete the business’s online presence is, including direct enquiries and, for trades that need it, booking or ordering.</p>}
    </div>
  );
}

function Findings({ findings }: { findings: Finding[] }) {
  const problems = findings.filter((f) => f.status === 'fail' || f.status === 'warn');
  const [view, setView] = useState<'problems' | 'all'>('problems');
  const shown = view === 'all' || !problems.length ? findings : problems;
  const groups = useMemo(() => {
    const bad = (a: Area) => findings.filter((f) => f.area === a && f.status === 'fail').length * 10 + findings.filter((f) => f.area === a && f.status === 'warn').length;
    return AREAS.map((area) => ({ area, items: shown.filter((f) => f.area === area).sort((a, b) => STATUS[a.status].order - STATUS[b.status].order) })).filter((g) => g.items.length).sort((a, b) => bad(b.area) - bad(a.area));
  }, [findings, shown]);
  return (
    <Panel bodyClass="" title="Findings" action={problems.length ? <Segmented label="Findings shown" value={view} onChange={setView} items={[{ id: 'problems', label: `To improve ${problems.length}` }, { id: 'all', label: `All ${findings.length}` }]} /> : undefined}>
      {!problems.length && <p className="border-b border-line px-4 py-3 text-sm text-fg-2">No problems were found by the checks that ran.</p>}
      {groups.map((g) => (
        <section key={g.area} className="grid gap-x-6 border-b border-line px-4 py-3 last:border-b-0 @3xl:grid-cols-[8.5rem_1fr]">
          <h3 className="py-1.5 text-sm text-fg-3">{AREA_LABEL[g.area]}</h3>
          <ul>
            {g.items.map((f) => (
              <li key={f.id} className="grid grid-cols-[4.75rem_1fr] gap-x-3 py-1.5 text-sm">
                <span className="flex h-5 items-center gap-1.5 text-xs text-fg-2"><span className="size-1.5 shrink-0 rounded-full" style={{ background: STATUS[f.status].color }} aria-hidden />{STATUS[f.status].label}</span>
                <span className="min-w-0"><span className="text-fg">{f.title}</span><span className="block text-fg-2 [overflow-wrap:anywhere]">{f.detail}</span></span>
              </li>
            ))}
          </ul>
        </section>
      ))}
    </Panel>
  );
}

const seconds = (v: number | null | undefined) => (v == null ? 'n/a' : `${(v / 1000).toFixed(2)} s`);
const ROWS: [string, (m: ViewportMetrics) => string][] = [
  ['Server response', (m) => seconds(m.ttfb)], ['First paint', (m) => seconds(m.fcp)], ['Main content visible', (m) => seconds(m.lcp)], ['Fully loaded', (m) => seconds(m.load)],
  ['Layout shift', (m) => (m.cls == null ? 'n/a' : m.cls.toFixed(3))], ['Downloaded', (m) => (m.bytes >= 1e6 ? `${(m.bytes / 1e6).toFixed(1)} MB` : `${Math.round(m.bytes / 1000)} KB`)], ['Requests', (m) => String(m.requests)]
];
function Metrics({ m }: { m: AnalysisDetail['analysis']['metrics'] }) {
  const views = [['Desktop', m as ViewportMetrics], ['Phone', m.mobile ?? null]] as const;
  return (
    <Panel title="Measurements">
      <table className="w-full text-sm">
        <thead><tr className="text-xs text-fg-3"><th className="pb-1.5 text-left font-normal"><span className="sr-only">Measurement</span></th>{views.map(([l]) => <th key={l} className="pb-1.5 text-right font-normal">{l}</th>)}</tr></thead>
        <tbody>{ROWS.map(([label, f]) => <tr key={label} className="border-t border-line"><th className="py-1.5 text-left font-normal text-fg-2">{label}</th>{views.map(([l, v]) => <td key={l} className="tnum py-1.5 text-right">{v ? f(v) : 'n/a'}</td>)}</tr>)}</tbody>
      </table>
      <p className="mt-3 text-xs text-fg-3">Lab values from one page load each, measured from this server. Visitors on phones and slower connections will see other numbers.</p>
    </Panel>
  );
}

const LANG: Record<string, string> = { en: 'English', ms: 'Malay', zh: 'Chinese', ta: 'Tamil' };
function DetectedList({ d }: { d: AnalysisDetail['analysis']['detected'] }) {
  const out = (href: string, text: string) => <a key={href} href={href} target="_blank" rel="noreferrer noopener nofollow" className="text-fg underline decoration-line-strong underline-offset-2 hover:decoration-fg">{text}</a>;
  const rows: [string, ReactNode[]][] = [
    ['Phone', d.phones ?? []], ['Email', d.emails ?? []], ['WhatsApp', (d.whatsapp ?? []).map((u) => out(u, hostLabel(u)))], ['Social', (d.socials ?? []).map((s) => out(s.url, s.network.replace(/^./, (c) => c.toUpperCase())))],
    ['Booking', d.booking ?? []], ['Shop', d.store ?? []], ['Languages', (d.languages ?? []).map((l) => LANG[l] ?? l)], ['Technology', d.technologies ?? []]
  ];
  return (
    <Panel title="Found on the page">
      <dl className="grid gap-2 text-sm">
        {rows.map(([label, items]) => (
          <div key={label} className="grid grid-cols-[6rem_1fr] gap-3">
            <dt className="text-fg-3">{label}</dt>
            <dd className={cx('flex min-w-0 flex-wrap gap-x-3 gap-y-0.5 [overflow-wrap:anywhere]', !items.length && 'text-fg-3')}>{items.length ? items.map((x, i) => <span key={i} className="min-w-0">{x}</span>) : 'None found'}</dd>
          </div>
        ))}
      </dl>
    </Panel>
  );
}

export const ReportSkeleton = () => (
  <div className="grid gap-4 lg:grid-cols-2" aria-label="Loading the analysis" role="status"><Skeleton className="aspect-[16/10]" /><Skeleton className="h-64" /><Skeleton className="h-72 lg:col-span-2" /></div>
);

/** One finished, running or failed analysis. Adapts to the width it is given, so it fits a page or a tab. */
export function AnalysisReport({ analysisId, onFinished }: { analysisId: string; /** Called once when a running analysis ends. */ onFinished?: () => void }) {
  const { data, error, mutate } = useApi<AnalysisDetail>(`/api/analyses/${analysisId}`, { refreshInterval: (d) => (d && isActive(d.analysis) ? POLL : 0), keepPreviousData: false });
  const active = data ? isActive(data.analysis) : false;
  const was = useRef(false);
  useEffect(() => {
    if (was.current && data && !active) onFinished?.();
    was.current = active;
  }, [active, data, onFinished]);
  if (error && !data) return <ErrorNote onRetry={() => mutate()}>{errorText(error)}</ErrorNote>;
  if (!data) return <ReportSkeleton />;
  const { analysis: a, business, files } = data;
  const shown = a.final_url ?? a.url;
  const open = a.status === 'done' && a.site_status === 'verified';
  return (
    <div className="@container flex min-w-0 flex-col gap-4">
      <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1.5 text-sm">
        <ResultBadge a={a} />
        <a href={shown} target="_blank" rel="noreferrer noopener nofollow" className="inline-flex min-w-0 items-center gap-1 text-fg hover:underline"><span className="truncate">{hostLabel(shown)}</span><ExternalLink className="size-3 shrink-0 text-fg-3" aria-label="opens in a new tab" /></a>
        <span className="text-xs text-fg-3">{active ? 'Started' : 'Tested'} {dateTime(a.finished_at ?? a.created_at)}</span>
      </div>
      {active && <Panel><Progress job={a.job} /><p className="mt-3 text-xs text-fg-3">A test takes about 15 to 60 seconds. You can leave this page.</p></Panel>}
      {a.status === 'failed' && <ErrorNote>The test did not finish. {a.error ?? 'The background worker stopped before it was done.'} Run it again.</ErrorNote>}
      {a.status === 'done' && !open && (
        <Panel>
          <p className="text-sm">{a.explanation}</p>
          <p className="mt-1 text-xs text-fg-3">No scores were calculated, because the website itself was not seen.</p>
        </Panel>
      )}
      {(open || (a.status === 'done' && files.length > 0)) && (
        <div className={cx('grid gap-4', open && '@3xl:grid-cols-[3fr_2fr]')}>
          <div className={cx('min-w-0', !open && 'max-w-2xl')}><Screens files={files} name={business.name} /></div>
          {open && <Panel><Scores scores={a.scores} maturity={a.metrics.maturity} /></Panel>}
        </div>
      )}
      {open && <Findings findings={a.findings} />}
      {open && <div className="grid items-start gap-4 @3xl:grid-cols-2"><Metrics m={a.metrics} /><DetectedList d={a.detected} /></div>}
    </div>
  );
}

/** The newest analysis of a business with its history and a button to run another. For the lead profile. */
export function LatestAnalysis({ businessId, canRun }: { businessId: string; canRun: boolean }) {
  const path = `/api/businesses/${businessId}/analyses`;
  const { data, error, mutate } = useApi<AnalysisHistory>(path, { refreshInterval: (d) => (d?.pending ? POLL : 0) });
  const { mutate: refresh } = useSWRConfig();
  const toast = useToast();
  const [chosen, setChosen] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [url, setUrl] = useState('');
  const pending = data?.pending ?? null;

  // The business record changes when a test ends: status, contacts, score and timeline.
  const reload = () => void refresh((k) => typeof k === 'string' && k.startsWith(`/api/businesses/${businessId}`));
  const was = useRef(false);
  useEffect(() => {
    if (was.current && !pending) void refresh((k) => typeof k === 'string' && k.startsWith(`/api/businesses/${businessId}`));
    was.current = !!pending;
  }, [pending, refresh, businessId]);

  const start = async (address?: string) => {
    setBusy(true);
    try {
      await api(path, { body: address ? { url: address } : {} });
      setChosen(null);
      setUrl('');
      await mutate();
    } catch (e) {
      toast(errorText(e), { tone: 'error' });
    } finally {
      setBusy(false);
    }
  };
  if (error && !data) return <ErrorNote onRetry={() => mutate()}>{errorText(error)}</ErrorNote>;
  if (!data) return <ReportSkeleton />;

  const { items, business } = data;
  const current = items.find((i) => i.id === chosen) ?? items[0];
  if (!current)
    return (
      <Panel>
        {pending ? <Progress job={pending} /> : (
          <>
            <p className="text-base font-medium">{business.website_url ? 'This website has not been tested yet' : 'No website address on record'}</p>
            <p className="mt-1 max-w-xl text-sm text-fg-3">
              {business.website_url ? `The test opens ${hostLabel(business.website_url)} at three screen sizes, takes screenshots and checks how well it works.` : business.website_status === 'not_found' ? 'A search found none. If you know one, enter it here.' : 'Enter the address if you know it, or let KODE SCOUT try the likely ones. That is a check of a few addresses and not a full search.'}
            </p>
            {canRun && (business.website_url ? <Button variant="primary" className="mt-4" busy={busy} onClick={() => start()}>Analyse website</Button> : (
              <form className="mt-4 flex max-w-xl flex-wrap gap-2" onSubmit={(e: FormEvent) => { e.preventDefault(); if (url.trim()) void start(url.trim()); }}>
                <Input aria-label="Website address" placeholder="klinikabc.com.my" value={url} onChange={(e) => setUrl(e.target.value)} className="min-w-48 flex-1" inputMode="url" autoCapitalize="none" autoCorrect="off" />
                <Button type="submit" variant="primary" busy={busy} disabled={!url.trim()}>Analyse</Button>
                <Button busy={busy} onClick={() => start()}>Try likely addresses</Button>
              </form>
            ))}
            {!!business.website_checks.length && (
              <details className="mt-4 text-sm">
                <summary className="cursor-pointer text-fg-2 hover:text-fg">What was checked</summary>
                <ul className="mt-2 grid gap-1 text-fg-3">{business.website_checks.slice(-8).reverse().map((c, i) => <li key={i}><span className="tnum text-xs">{dateTime(c.at)}</span> {c.detail}</li>)}</ul>
              </details>
            )}
          </>
        )}
      </Panel>
    );
  return (
    <div className="flex min-w-0 flex-col gap-4">
      {(canRun || items.length > 1) && (
        <div className="flex flex-wrap items-center justify-between gap-2">
          {items.length > 1 ? <Select aria-label="Analysis shown" value={current.id} onChange={(e) => setChosen(e.target.value)} className="!w-56">{items.map((i, n) => <option key={i.id} value={i.id}>{dateTime(i.created_at)}{n === 0 ? ' (latest)' : ''}</option>)}</Select> : <span />}
          {canRun && <Button size="sm" busy={busy || !!pending} onClick={() => start()}>{pending ? 'Running' : 'Run again'}</Button>}
        </div>
      )}
      <AnalysisReport key={current.id} analysisId={current.id} onFinished={reload} />
    </div>
  );
}
