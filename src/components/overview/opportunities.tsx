'use client';
import Link from 'next/link';
import { useState } from 'react';
import { errorText, qs, useApi } from '@/lib/client';
import { STATE_NAMES } from '@/lib/format';
import type { ScoreBreakdown } from '@/lib/intel';
import { SCORE_BANDS, WEBSITE_STATUS } from '@/lib/stages';
import { INDUSTRIES, industryById } from '@/lib/taxonomy';
import type { Business } from '@/lib/types';
import { SampleBadge, Score, SiteBadge, StageBadge } from '../lead';
import { ServiceBadges } from '../profile/analyst-panel';
import { useViewer } from '../shell';
import { Button, buttonClass, cx, Empty, ErrorNote, PageHeader, Select, Skeleton } from '../ui';
import { useTr } from '../i18n';

interface Data { items: (Business & { score_breakdown: ScoreBreakdown | null })[]; total: number; bands: Record<string, number> }
const NEED = ['missing_website', 'mobile', 'outdated', 'conversion', 'booking'];
const LIMIT = 20;

/** Leads ranked by evidence, each with the reasons behind its rank. */
export function Opportunities() {
  const tr = useTr();
  const { org } = useViewer();
  const [band, setBand] = useState('');
  const [industry, setIndustry] = useState('');
  const [state, setState] = useState('');
  const [site, setSite] = useState('');
  const [minConfidence, setMin] = useState('');
  const [pages, setPages] = useState(1);
  const path = `/api/opportunities${qs({ band, industry, state, website_status: site, min_confidence: minConfidence, limit: LIMIT * pages })}`;
  const { data, error, isLoading, mutate } = useApi<Data>(path);
  const change = (f: (v: string) => void) => (e: { target: { value: string } }) => { f(e.target.value); setPages(1); };
  return (
    <>
      <PageHeader title={tr('Opportunities')} description={tr('Leads that are not yet contacted, ranked by evidence of a need you can help with. The score is not a chance of purchase.')} />
      <div className="mb-4 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
        <Select aria-label={tr('Industry')} value={industry} onChange={change(setIndustry)} className="sm:max-w-52"><option value="">{tr('All industries')}</option>{INDUSTRIES.map((x) => <option key={x.id} value={x.id}>{tr(x.label.en)}</option>)}</Select>
        <Select aria-label={tr('State')} value={state} onChange={change(setState)} className="sm:max-w-44"><option value="">{tr('All states')}</option>{Object.entries(STATE_NAMES).map(([k, v]) => <option key={k} value={k}>{tr(v)}</option>)}</Select>
        <Select aria-label={tr('Website status')} value={site} onChange={change(setSite)} className="sm:max-w-52"><option value="">{tr('Any website status')}</option>{Object.entries(WEBSITE_STATUS).map(([k, v]) => <option key={k} value={k}>{tr(v.label)}</option>)}</Select>
        <Select aria-label={tr('Evidence confidence')} value={minConfidence} onChange={change(setMin)} className="sm:max-w-52"><option value="">{tr('Any confidence')}</option><option value="60">{tr('60% confidence or more')}</option><option value="80">{tr('80% confidence or more')}</option></Select>
      </div>
      <div role="group" aria-label={tr('Score band')} className="mb-4 grid grid-cols-2 overflow-hidden rounded-lg border border-line sm:grid-cols-5">
        {SCORE_BANDS.map((b, k) => {
          const max = k ? SCORE_BANDS[k - 1]!.min - 1 : 100;
          return (
            <button key={b.id} type="button" aria-pressed={band === b.id} onClick={() => { setBand(band === b.id ? '' : b.id); setPages(1); }} className={cx('border-b border-r border-line px-4 py-3 text-left transition-colors last:border-r-0 sm:border-b-0', band === b.id ? 'bg-steel' : 'bg-graphite hover:bg-slate')}>
              <span className="tnum block text-lg font-semibold" style={{ color: b.color }}>{data?.bands[b.id] ?? 0}</span>
              <span className="block text-xs text-fg-2">{tr(b.label)}</span><span className="tnum block text-2xs text-fg-3">{tr('{0} to {1}', b.min, max)}</span>
            </button>
          );
        })}
      </div>
      {error ? <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote> : isLoading && !data ? <div className="flex flex-col gap-2">{Array.from({ length: 5 }, (_, k) => <Skeleton key={k} className="h-24" />)}</div> : !data?.items.length ? (<div className="panel"><Empty title={tr('No opportunities here')} action={<Link href="/discover" className={buttonClass('primary')}>{tr('Find businesses')}</Link>}>{tr('Save businesses from Discover, or change the filters.')}</Empty></div>) : (<ol className="panel">
          {data.items.map((b) => {
            const why = (b.score_breakdown?.factors ?? []).filter((f) => NEED.includes(f.id) && f.applicable && f.value).sort((x, y) => y.points - x.points).slice(0, 3);
            return (
              <li key={b.id} className="border-b border-line last:border-b-0">
                <Link href={`/leads/${b.id}`} className="grid gap-x-6 gap-y-2 px-4 py-3.5 transition-colors hover:bg-slate md:grid-cols-[8.5rem_minmax(0,1fr)_minmax(0,1.3fr)_10rem]">
                  <span><Score value={b.opportunity_score} confidence={b.score_confidence} /><span className="tnum mt-1 block text-xs text-fg-3">{tr('{0}% confidence', b.score_confidence ?? 0)}</span></span>
                  <span className="min-w-0"><span className="flex items-center gap-2"><span className="truncate text-sm font-medium">{b.name}</span>{b.is_sample && <SampleBadge />}</span><span className="block truncate text-xs text-fg-3">{[b.industry && tr(industryById.get(b.industry)?.label.en), tr.place(b)].filter(Boolean).join(tr(', '))}</span><span className="mt-1.5 flex flex-wrap gap-1.5"><SiteBadge status={b.website_status} listed={!!b.website_url} /><StageBadge stage={b.stage} /></span></span>
                  <span className="flex flex-col gap-0.5 text-xs text-fg-2">{why.length ? why.map((f) => <span key={f.id}>{tr(f.reason)}</span>) : <span className="text-fg-3">{tr('No clear need on record. Check the website.')}</span>}</span>
                  <span className="flex flex-col gap-1.5 text-xs md:items-end md:text-right"><span className="tnum">{b.scope_low === null ? tr('Scope unknown') : tr.moneyRange(b.scope_low, b.scope_high, org.currency)}</span><ServiceBadges services={b.recommended_services.slice(0, 2)} /></span>
                </Link>
              </li>
            );
          })}
        </ol>)}
      {data && data.items.length < data.total && <div className="mt-4 flex justify-center"><Button busy={isLoading} onClick={() => setPages((p) => p + 1)}>{tr('Show more of {0}', data.total)}</Button></div>}
    </>
  );
}
