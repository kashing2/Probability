'use client';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import type { ProviderInfo } from '@/lib/discovery';
import { num } from '@/lib/format';
import type { OrgSettings } from '@/lib/settings';
import { useViewer } from '../shell';
import { Badge, Button, Checkbox, ErrorNote, Field, Input, Skeleton, useToast } from '../ui';
import { SaveRow, Section, type Save } from './settings';
import { useTr } from '../i18n';

interface Datasets {
  syncs: { dataset: string; country: string; release: string; status: string; rows: number; error: string | null; started_at: string; finished_at: string | null }[];
  job: { id: string; status: string; progress: { message?: string }; error: string | null } | null;
  providers: ProviderInfo[];
}
interface Usage { ai: { configured: boolean; reason?: string; provider?: string; model?: string }; month: { provider: string; operation: string; calls: number; usd: number; input: number | null; output: number | null }[]; files: { n: number; bytes: number }; search: { configured: boolean; used: number; limit: number } }
const NAMES: Record<string, string> = { overture: 'Business listings', divisions: 'Boundaries', transportation: 'Roads' };

export function DataTab({ settings, save, write }: { settings: OrgSettings; save: Save; write: boolean }) {
  const tr = useTr();
  const { org } = useViewer();
  const toast = useToast();
  const sets = useApi<Datasets>('/api/datasets', { refreshInterval: (d) => (d?.job && ['queued', 'running'].includes(d.job.status) ? 3000 : 0) });
  const usage = useApi<Usage>('/api/usage');
  const [ai, setAi] = useState(settings.ai);
  const running = !!sets.data?.job && ['queued', 'running'].includes(sets.data.job.status);
  const spent = usage.data?.month.reduce((s, m) => s + m.usd, 0) ?? 0;
  return (
    <>
      <Section title={tr('Where businesses come from')} text={tr('Each source sets its own rules for storing, exporting and crediting its data. KODE SCOUT follows them.')}>
        {sets.error ? <ErrorNote onRetry={() => sets.mutate()}>{tr(errorText(sets.error))}</ErrorNote> : !sets.data ? <Skeleton className="h-40" /> : (<ul>{sets.data.providers.map((p) => (
            <li key={p.id} className="border-t border-line py-3 first:border-t-0 first:pt-0">
              <p className="flex flex-wrap items-center gap-2 text-sm font-medium">{tr(p.name)}<Badge color={p.available ? '#3fb27f' : '#71717a'}>{p.available ? tr('Ready') : tr('Not available')}</Badge></p>
              <p className="mt-0.5 text-xs text-fg-2">{tr(p.description)}</p>
              <p className="mt-0.5 text-xs text-fg-3">{tr(p.detail)}</p>
              <p className="mt-0.5 text-xs text-fg-3">{tr('Licence:')}{' '}<a href={p.policy.licenceUrl} target="_blank" rel="noreferrer" className="underline hover:text-fg">{p.policy.licence}</a>. {p.policy.storable ? (p.policy.retentionDays ? tr('Kept for up to {0} days.', p.policy.retentionDays) : tr('May be kept.')) : tr('Results may be viewed but not stored.')} {p.policy.exportAllowed ? tr('May be exported with credit.') : tr('May not be exported.')} {tr(p.policy.cost)}</p>
            </li>
          ))}</ul>)}
      </Section>
      <Section title={tr('Open data on this server')} action={write && <Button size="sm" busy={running} onClick={async () => { try { await api('/api/datasets', { method: 'POST' }); toast(tr('Update queued. It takes a few minutes.')); void sets.mutate(); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); } }}>{tr('Update now')}</Button>}>
        {!sets.data ? <Skeleton className="h-16" /> : !sets.data.syncs.length ? <p className="text-sm text-fg-3">{tr('Nothing loaded yet. Discover needs the business listings.')}</p> : (<ul>{sets.data.syncs.map((s) => <li key={`${s.dataset}${s.country}`} className="grid gap-x-4 border-t border-line py-2 text-sm first:border-t-0 sm:grid-cols-[minmax(0,1fr)_8rem_10rem]"><span>{tr(NAMES[s.dataset]) || s.dataset}, {s.country}<span className="block text-xs text-fg-3">{tr('Release {0}{1}', s.release, s.error ? `. ${s.error}` : '')}</span></span><span className="tnum text-fg-2 sm:text-right">{num(s.rows)}</span><span className="text-xs leading-5 text-fg-3 sm:text-right">{s.finished_at ? tr.date(s.finished_at, org.timezone) : tr('Not finished')}</span></li>)}</ul>)}
        {running && <p className="mt-2 text-xs text-fg-3" role="status">{tr(sets.data!.job!.progress.message) || tr('Waiting for the worker')}</p>}
        {sets.data?.job?.status === 'failed' && <p className="mt-2 text-xs text-bad">{tr('The last update failed: {0}', tr(sets.data.job.error))}</p>}
      </Section>
      <Section title={tr('Web search')} text={tr('Confirms whether a business has a website. Without it, a missing website stays "unknown".')}>
        {!usage.data ? <Skeleton className="h-6" /> : usage.data.search.configured ? <p className="text-sm">{tr('Connected to {0}. {1} of {2} searches used this month.', 'Tavily', num(usage.data.search.used), num(usage.data.search.limit))}</p> : <p className="text-sm text-fg-2">{tr('Not connected. Set TAVILY_API_KEY on the server to connect one.')}</p>}
      </Section>
      <Section title={tr('AI')} text={tr('A language model can write richer analysis and drafts. Without one, a built-in rules engine does the same jobs, and every result says which was used.')}>
        {usage.error ? <ErrorNote onRetry={() => usage.mutate()}>{tr(errorText(usage.error))}</ErrorNote> : !usage.data ? <Skeleton className="h-24" /> : (<>
            <p className="mb-4 text-sm">{usage.data.ai.configured ? <>{tr('Connected to {0}, model {1}.', usage.data.ai.provider, usage.data.ai.model)}</> : <><span className="text-fg-2">{tr('Not connected. {0}', tr(usage.data.ai.reason))}</span> <span className="text-fg-3">{tr('Set AI_PROVIDER and AI_API_KEY on the server to connect one.')}</span></>}</p>
            <div className="grid items-end gap-4 sm:grid-cols-2">
              <Checkbox label={tr('Use the language model when it is connected')} disabled={!write} checked={ai.enabled} onChange={(e) => setAi({ ...ai, enabled: e.target.checked })} />
              <Checkbox label={tr('Also let it rewrite the copy of website concepts')} disabled={!write || !ai.enabled} checked={ai.conceptCopy} onChange={(e) => setAi({ ...ai, conceptCopy: e.target.checked })} />
              <Field label={tr('Monthly budget (USD)')} hint={tr('When it is used up, the rules engine takes over until next month.')}>{(id) => <Input id={id} type="number" min={0} max={10000} disabled={!write} value={ai.monthlyBudgetUsd} onChange={(e) => setAi({ ...ai, monthlyBudgetUsd: Math.max(0, Math.min(10000, Number(e.target.value) || 0)) })} />}</Field>
            </div>
            <SaveRow write={write} dirty={JSON.stringify(ai) !== JSON.stringify(settings.ai)} onSave={() => save({ settings: { ai } })} />
          </>)}
      </Section>
      <Section title={tr('Usage this month')}>
        {!usage.data ? <Skeleton className="h-16" /> : (<>
            {usage.data.month.length ? <ul className="mb-3">{usage.data.month.map((m) => <li key={m.provider + m.operation} className="flex justify-between gap-4 border-t border-line py-2 text-sm first:border-t-0"><span>{tr(m.operation.replace(/[._]/g, ' '))}<span className="text-fg-3">, {m.provider}</span></span><span className="tnum text-fg-2">{tr('{0} calls, US${1}', num(m.calls), m.usd.toFixed(2))}</span></li>)}</ul> : <p className="mb-3 text-sm text-fg-3">{tr('No paid services have been used.')}</p>}
            <p className="text-xs text-fg-3">{tr('US${0} of a US${1} budget. {2} stored files, {3} MB. As of {4}.', spent.toFixed(2), settings.ai.monthlyBudgetUsd, num(usage.data.files.n), (usage.data.files.bytes / 1e6).toFixed(1), tr.dateTime(new Date(), org.timezone))}</p>
          </>)}
      </Section>
    </>
  );
}
