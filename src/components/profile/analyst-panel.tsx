'use client';
import { useState } from 'react';
import type { AnalystContent, EvidenceItem } from '@/lib/intel';
import { serviceName } from '@/lib/analyst';
import { api, errorText, useApi } from '@/lib/client';
import { Badge, Button, Empty, ErrorNote, Panel, Skeleton, useToast } from '../ui';
import { useTr } from '../i18n';

interface Report { id: string; engine: string; model: string | null; content: AnalystContent; evidence: EvidenceItem[]; created_at: string; note?: string }

/** Superscript-style reference to the evidence list, so each claim can be traced. */
const Refs = ({ ids, index }: { ids: string[]; index: Map<string, number> }) => {
  const tr = useTr();
  return (
  <span className="ml-1.5 inline-flex gap-1 align-[1px]">
    {ids.filter((x) => index.has(x)).map((x) => <a key={x} href={`#ev-${x}`} onClick={() => reveal(`ev-${x}`)} aria-label={tr('Evidence {0}', index.get(x))} className="tnum rounded bg-steel px-1 text-2xs leading-4 text-fg-3 hover:text-fg">{index.get(x)}</a>)}
  </span>
);
};
const H = ({ children }: { children: string }) => <h3 className="mb-1.5 text-xs font-medium text-fg-3">{children}</h3>;

/** Opening a reference inside the closed list has to open the list first. */
function reveal(id: string) {
  const el = document.getElementById(id);
  el?.closest('details')?.setAttribute('open', '');
  el?.scrollIntoView({ block: 'center' });
}

export function AnalystPanel({ businessId, currency, canRun }: { businessId: string; currency: string; canRun: boolean }) {
  const tr = useTr();
  const { data, error, isLoading, mutate } = useApi<{ report: Report | null }>(`/api/businesses/${businessId}/report`);
  const [busy, setBusy] = useState(false);
  const toast = useToast();
  const run = async () => {
    setBusy(true);
    try {
      const r = await api<{ report: Report }>(`/api/businesses/${businessId}/report`, { method: 'POST' });
      await mutate(r, { revalidate: false });
      if (r.report.note) toast(r.report.note);
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(false);
  };
  const r = data?.report;
  const c = r?.content;
  const index = new Map(r?.evidence.map((e, k) => [e.id, k + 1]));
  return (
    <Panel title={tr('Business analyst')} action={r && canRun ? <Button size="sm" busy={busy} onClick={run}>{tr('Write again')}</Button> : null}>
      {error ? <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote> : isLoading ? <Skeleton className="h-40" /> : !c ? (<Empty title={tr('No report yet')} action={canRun && <Button variant="primary" busy={busy} onClick={run}>{tr('Write the report')}</Button>}>{tr('The analyst turns what is on record into a summary, likely needs, a scope with prices and questions to ask. Analyse the website first for a fuller report.')}</Empty>) : (<div className="flex flex-col gap-5">
          <div>
            <p className="max-w-[70ch] text-base leading-6">{tr(c.summary)}</p>
            <p className="mt-2 max-w-[70ch] text-sm text-fg-2">{tr(c.presence)}</p>
          </div>
          <div className="grid gap-5 lg:grid-cols-2">
            <section><H>{tr('Observed')}</H>
              {c.observed.length ? <ul className="flex flex-col gap-1.5 text-sm text-fg-2">{c.observed.map((o, k) => <li key={k}>{tr(o.text)}<Refs ids={o.evidence} index={index} /></li>)}</ul> : <p className="text-sm text-fg-3">{tr('Nothing notable is on record yet.')}</p>}
            </section>
            <section><H>{tr('Assumed, not confirmed')}</H>
              <ul className="flex flex-col gap-1.5 border-l border-dashed border-line-strong pl-3 text-sm text-fg-2">{c.assumptions.map((a, k) => <li key={k}>{tr(a)}</li>)}</ul>
            </section>
          </div>
          {!!c.opportunities.length && (<section><H>{tr('What could be improved')}</H>
              <ul className="grid gap-x-6 gap-y-3 sm:grid-cols-2">{c.opportunities.map((o, k) => <li key={k} className="text-sm"><span className="font-medium">{tr(o.title)}</span><Refs ids={o.evidence} index={index} /><p className="text-fg-2">{o.why}</p></li>)}</ul>
            </section>)}
          {!!c.solutions.length && (<section><H>{tr('What to propose')}</H>
              <ul className="flex flex-col">
                {c.solutions.map((s) => (
                  <li key={s.itemId} className="flex flex-wrap items-baseline gap-x-4 gap-y-0.5 border-t border-line py-2 text-sm">
                    <span className="min-w-44 font-medium">{s.name}</span><span className="min-w-0 flex-1 basis-60 text-fg-2">{tr(s.reason)}</span>
                    <span className="tnum whitespace-nowrap">{tr.moneyRange(s.low, s.high, currency)}</span><span className="tnum whitespace-nowrap text-xs text-fg-3">{tr('{0} to {1} weeks', s.weeks[0], s.weeks[1])}</span>
                  </li>
                ))}
              </ul>
              <p className="mt-1 text-sm text-fg-2">{tr(c.scope)}</p>
              <p className="mt-1 text-xs text-fg-3">{tr('Complexity: {0}. {1} Prices are ranges from your own catalogue, not a quote.', tr(c.complexity), tr(c.complexityReason))}</p>
            </section>)}
          <div className="grid gap-5 lg:grid-cols-2">
            <section><H>{tr('How to approach them')}</H><p className="text-sm text-fg-2">{tr(c.approach)}</p></section>
            <section><H>{tr('Questions to ask')}</H><ol className="flex list-decimal flex-col gap-1 pl-4 text-sm text-fg-2 marker:text-fg-3">{c.questions.map((q, k) => <li key={k}>{tr(q)}</li>)}</ol></section>
          </div>
          {!!c.portfolio.length && (<section><H>{tr('Work to show')}</H>
              <ul className="flex flex-col gap-1.5 text-sm">{c.portfolio.map((p) => <li key={p.id}>{p.url ? <a href={p.url} target="_blank" rel="noreferrer" className="font-medium hover:underline">{p.name}</a> : <span className="font-medium">{p.name}</span>} <span className="text-fg-2">{tr(p.reason)}</span></li>)}</ul>
            </section>)}
          <details className="border-t border-line pt-3 text-sm">
            <summary className="cursor-pointer text-fg-2 hover:text-fg">{tr('Evidence ({0})', r.evidence.length)}</summary>
            <ol className="mt-3 flex flex-col gap-1.5">
              {r.evidence.map((e, k) => (
                <li key={e.id} id={`ev-${e.id}`} className="flex scroll-mt-20 gap-2.5 rounded text-fg-2 target:bg-violet-tint">
                  <span className="tnum w-5 shrink-0 text-right text-xs leading-5 text-fg-3">{k + 1}</span><span className="min-w-0 break-words">{tr(e.statement)} <span className="text-xs text-fg-3">{tr(e.source)}{e.at ? `, ${tr.date(e.at)}` : ''}</span></span>
                </li>
              ))}
            </ol>
          </details>
          <p className="text-xs text-fg-3">{tr('{0} on {1}.', r.engine === 'rules' ? tr('Written by the built-in rules engine') : tr('Written by {0}, checked against the evidence', r.model ?? r.engine), tr.dateTime(r.created_at))}</p>
        </div>)}
    </Panel>
  );
}
export const ServiceBadges = ({ services }: { services: string[] }) => {
  const tr = useTr();
  return <span className="flex flex-wrap gap-1">{services.map((s) => <Badge key={s}>{tr(serviceName(s))}</Badge>)}</span>;
};
