'use client';
import { Download } from 'lucide-react';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import { rate, type Analytics, type MetricId, type Rate } from '@/lib/analytics';
import { SERVICE_IDS, SERVICE_LABEL } from '@/lib/catalogue';
import { qs, useApi } from '@/lib/client';
import { BOM, toCsv } from '@/lib/csv';
import { addDays, klDay } from '@/lib/dates';
import { num, STATE_NAMES } from '@/lib/format';
import { SCORE_BANDS, stageById, WEBSITE_STATUS } from '@/lib/stages';
import { industryById, INDUSTRIES } from '@/lib/taxonomy';
import { useMembers } from '../crm/hooks';
import { sourceLabel } from '../crm/labels';
import { useViewer } from '../shell';
import { Button, buttonClass, Checkbox, cx, Empty, ErrorNote, Input, Menu, MenuItem, PageHeader, Panel, Segmented, Select, Skeleton } from '../ui';
import { bucketLabel, Funnel, isPartial, Timeline } from './charts';
import { Bars, HATCH, Info, INK, Name, Parts, pct } from './parts';
import { PerformanceTable, PlainTable } from './tables';
import { useTr } from '../i18n';

const PERIODS = [['30', 'Last 30 days'], ['90', 'Last 90 days'], ['365', 'Last 12 months'], ['all', 'All time'], ['custom', 'Choose dates']] as const;
const KEYS = ['period', 'from', 'to', 'state', 'industry', 'person', 'source', 'service', 'samples'] as const;
type Filters = Record<(typeof KEYS)[number], string>;
const LEAD_KEYS = ['state', 'industry', 'person', 'source', 'service'] as const;
const industryName = (id: string) => (id ? (industryById.get(id)?.label.en ?? id) : 'Not known');
const serviceName = (id: string) => (id ? (SERVICE_LABEL[id as keyof typeof SERVICE_LABEL]?.en ?? id) : 'No service set');
const days = (n: number) => `${num(Math.round(n))} ${Math.round(n) === 1 ? 'day' : 'days'}`;

export function AnalyticsView() {
  const tr = useTr();
  const params = useSearchParams();
  const { org } = useViewer();
  const members = useMembers();
  const [f, setF] = useState<Filters>(() => Object.fromEntries(KEYS.map((k) => [k, params.get(k) ?? (k === 'period' ? (params.get('from') ? 'custom' : '90') : '')])) as Filters);
  const set = (p: Partial<Filters>) => setF((x) => ({ ...x, ...p }));
  useEffect(() => {
    const url = `/analytics${qs({ ...f, period: f.period === '90' ? '' : f.period, from: f.period === 'custom' ? f.from : '', to: f.period === 'custom' ? f.to : '' })}`;
    if (url !== location.pathname + location.search) window.history.replaceState(null, '', url);
  }, [f]);

  const today = klDay();
  const range = f.period === 'custom' ? { from: f.from, to: f.to } : f.period === 'all' ? {} : { from: addDays(today, 1 - Number(f.period || 90)), to: '' };
  const backwards = f.period === 'custom' && !!f.from && !!f.to && f.from > f.to;
  const { data, error, isValidating, mutate } = useApi<Analytics>(backwards ? null : `/api/analytics${qs({ ...range, state: f.state, industry: f.industry, person: f.person, source: f.source, service: f.service, samples: f.samples })}`);
  const filtered = LEAD_KEYS.some((k) => f[k]);
  const nothing = data && !data.leads.discovered && !data.money.deals && !data.money.open.deals && !data.money.won;

  return (
    <div>
      <PageHeader title={tr('Analytics')} description={tr('What became of the leads you found, and what they brought in.')} actions={data && !nothing && <Downloads data={data} />} />
      <div role="group" aria-label={tr('Filters')} className="mb-4 flex flex-wrap items-center gap-2 max-md:grid max-md:grid-cols-2">
        <Select aria-label={tr('Period')} value={f.period} onChange={(e) => set(e.target.value === 'custom' ? { period: 'custom', from: f.from || addDays(today, -89), to: f.to || today } : { period: e.target.value })} className="md:!w-40">{PERIODS.map(([v, l]) => <option key={v} value={v}>{tr(l)}</option>)}</Select>
        {f.period === 'custom' && <><Input type="date" aria-label={tr('From')} max={f.to || today} value={f.from} onChange={(e) => set({ from: e.target.value })} className="md:!w-36" /><Input type="date" aria-label={tr('To')} min={f.from} value={f.to} onChange={(e) => set({ to: e.target.value })} className="md:!w-36" /></>}
        <Select aria-label={tr('Industry')} value={f.industry} onChange={(e) => set({ industry: e.target.value })} className="md:!w-40"><option value="">{tr('Any industry')}</option>{INDUSTRIES.map((i) => <option key={i.id} value={i.id}>{tr(i.label.en)}</option>)}</Select>
        <Select aria-label={tr('State')} value={f.state} onChange={(e) => set({ state: e.target.value })} className="md:!w-36"><option value="">{tr('Any state')}</option>{Object.entries(STATE_NAMES).map(([k, v]) => <option key={k} value={k}>{tr(v)}</option>)}</Select>
        <Select aria-label={tr('Salesperson')} value={f.person} onChange={(e) => set({ person: e.target.value })} className="md:!w-40"><option value="">{tr('Any salesperson')}</option><option value="none">{tr('Unassigned')}</option>{members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</Select>
        <Select aria-label={tr('Acquisition source')} value={f.source} onChange={(e) => set({ source: e.target.value })} className="md:!w-36"><option value="">{tr('Any source')}</option>{['manual', 'csv', 'overture', 'google_places', 'osm'].map((s) => <option key={s} value={s}>{tr(sourceLabel(s))}</option>)}</Select>
        <span className="flex items-center gap-1.5"><Select aria-label={tr('Service')} value={f.service} onChange={(e) => set({ service: e.target.value })} className="md:!w-40"><option value="">{tr('Any service')}</option>{SERVICE_IDS.map((s) => <option key={s} value={s}>{tr(SERVICE_LABEL[s].en)}</option>)}</Select>{f.service && <Info id="service" name="this filter" />}</span>
        {filtered && <Button variant="ghost" onClick={() => set(Object.fromEntries(LEAD_KEYS.map((k) => [k, ''])))}>{tr('Clear filters')}</Button>}
      </div>

      {backwards && <p role="alert" className="mb-4 text-sm text-bad">{tr('The start date is after the end date.')}</p>}
      {error && <div className="mb-4"><ErrorNote onRetry={() => void mutate()}>{tr(error.message)}</ErrorNote></div>}
      {!data && !error && !backwards && <div className="space-y-4"><Skeleton className="h-96" /><div className="grid gap-4 md:grid-cols-2"><Skeleton className="h-64" /><Skeleton className="h-64" /></div></div>}
      {data && (<div className={cx('transition-opacity', isValidating && 'opacity-60')} aria-busy={isValidating}>
          {(data.samples.excluded > 0 || data.samples.included) && (<div className={cx('mb-4 flex flex-wrap items-center justify-between gap-x-4 gap-y-1 rounded-md border px-3 py-2 text-sm', data.samples.included ? 'border-warn/50 text-warn' : 'border-line text-fg-2')}>
              {data.samples.included ? tr('Sample leads are included. These figures do not describe your real sales.') : tr('{0} sample {1} left out of these figures.', num(data.samples.excluded), data.samples.excluded === 1 ? 'lead is' : 'leads are')}
              <Checkbox label={tr('Include sample leads')} checked={data.samples.included} onChange={(e) => set({ samples: e.target.checked ? 'true' : '' })} />
            </div>)}
          {nothing ? (<Panel><Empty title={filtered ? tr('Nothing matches these filters') : f.period === 'all' ? tr('Your figures start with the first lead') : tr('Nothing happened in this period')}
              action={filtered ? <Button onClick={() => set(Object.fromEntries(LEAD_KEYS.map((k) => [k, ''])))}>{tr('Clear filters')}</Button> : f.period !== 'all' ? <Button onClick={() => set({ period: 'all' })}>{tr('Show all time')}</Button> : <Link href="/discover" className={buttonClass('primary')}>{tr('Find businesses')}</Link>}>
              {filtered ? tr('No leads or deals fit all of them together.') : f.period === 'all' ? tr('Save a business as a lead, then log contacts, move stages and record deals. This page counts them as you go.') : tr('No leads were added and no deals were open or won.')}
            </Empty></Panel>) : <Report d={data} currency={org.currency} />}
        </div>)}
    </div>
  );
}

function Report({ d, currency }: { d: Analytics; currency: string }) {
  const tr = useTr();
  const [table, setTable] = useState<'chart' | 'table'>('chart');
  const { leads: l, money: m } = d;
  const period = d.period.from ? tr('{0} to {1}', tr.date(`${d.period.from}T12:00:00+08:00`), tr.date(`${d.period.to}T12:00:00+08:00`)) : '';
  const rm = (n: number | null) => tr.money(n, currency);
  const both = Math.max(m.revenue, m.open.value, 1);
  const f = l.followUps;
  return (
    <div className="space-y-4">
      <Panel title={<>{tr('From discovery to sale')}{' '}<Info id="funnel" name="this funnel" /></>} action={<span className="tnum text-xs text-fg-3 max-md:hidden">{period}</span>}>
        {l.discovered ? <Funnel steps={l.funnel} /> : <p className="py-10 text-center text-sm text-fg-3">{tr('No leads were discovered in this period. The figures below are about deals from earlier leads.')}</p>}
        <dl className="mt-6 grid grid-cols-2 gap-x-6 gap-y-5 border-t border-line pt-4 md:grid-cols-3 xl:grid-cols-6">
          {([[tr('Verified'), 'verified', rate(l.verified, l.discovered), 'leads'], [tr('Contact rate'), 'contact', l.contact, 'leads'], [tr('Reply rate'), 'reply', l.reply, 'contacted'], [tr('Meeting rate'), 'meeting', l.meeting, 'contacted'], [tr('Proposals won'), 'proposal', l.proposal, 'proposals'], [tr('Closing rate'), 'closing', l.closing, tr('with a result')]] as [string, MetricId, Rate, string][]).map(([name, id, r, unit]) => (
            <div key={id}><dt><Name info={id}>{name}</Name></dt><dd className="mt-0.5"><span className={cx('block text-xl leading-7', r.value === null && 'text-fg-3')}>{tr(pct(r))}</span><Parts rate={r} unit={tr(unit)} /></dd></div>
          ))}
        </dl>
      </Panel>

      <div className="grid gap-4 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)]">
        <Panel title={tr('Money')} action={<span className="tnum text-xs text-fg-3 max-md:hidden">{tr('Deals closed {0}', period)}</span>} bodyClass="">
          <div className="grid sm:grid-cols-2">
            <div className="p-4 sm:border-r sm:border-line">
              <Name info="revenue">{tr('Revenue won')}</Name>
              <p className="mt-1 text-2xl leading-9">{rm(m.revenue)}</p>
              <div className="my-3 h-3 bg-transparent"><div className="h-full rounded-r" style={{ width: `${(m.revenue / both) * 100}%`, minWidth: m.revenue ? 2 : 0, background: INK.won }} /></div>
              <p className="tnum text-xs text-fg-3">{m.deals ? tr('{0} {1} won in this period', num(m.deals), m.deals === 1 ? 'deal' : 'deals') : tr('No deals were won in this period')}</p>
              <p className="mt-4 flex items-baseline justify-between gap-3 border-t border-line pt-3"><Name info="averageDeal">{tr('Average deal')}</Name><span className="tnum text-sm">{m.averageDeal === null ? <span className="text-fg-3">{tr('No data')}</span> : rm(m.averageDeal)}</span></p>
            </div>
            <div className="p-4 max-sm:border-t max-sm:border-line">
              <Name info="open">{tr('Open today, not revenue')}</Name>
              <p className="mt-1 text-2xl leading-9 text-fg-2">{rm(m.open.value)}</p>
              <div className="my-3 h-3"><div className={cx('h-full rounded-r', m.open.value > 0 && 'border border-fg-3')} style={{ width: `${(m.open.value / both) * 100}%`, minWidth: m.open.value ? 2 : 0, background: HATCH }} /></div>
              <p className="tnum text-xs text-fg-3">{m.open.deals ? tr('{0} open {1} may or may not be won.', num(m.open.deals), m.open.deals === 1 ? 'deal. It' : 'deals. They') : tr('No deals are open')}</p>
              {!!m.open.stages.length && <ul className="mt-4 space-y-1.5 border-t border-line pt-3 text-xs">{m.open.stages.map((s) => <li key={s.stage} className="flex justify-between gap-3"><span className="text-fg-2">{tr(stageById[s.stage].label)}</span><span className="tnum">{rm(s.value)}</span></li>)}</ul>}
            </div>
          </div>
          {!!m.services.length && (<div className="border-t border-line p-4">
              <p className="mb-2"><Name info="services">{tr('By service')}</Name></p>
              <table className="w-full text-sm"><thead><tr className="text-xs text-fg-3"><th scope="col" className="pb-1.5 text-left font-medium">{tr('Service')}</th><th scope="col" className="pb-1.5 text-right font-medium">{tr('Won')}</th><th scope="col" className="pb-1.5 text-right font-medium">{tr('Revenue')}</th><th scope="col" className="pb-1.5 text-right font-medium">{tr('Open today')}</th></tr></thead>
                <tbody>{m.services.map((s) => <tr key={s.id} className="border-t border-line"><th scope="row" className="py-1.5 text-left font-normal">{tr(serviceName(s.id))}</th><td className="tnum text-right">{num(s.won)}</td><td className="tnum text-right">{rm(s.revenue)}</td><td className="tnum text-right text-fg-3">{rm(s.open)}</td></tr>)}</tbody></table>
            </div>)}
        </Panel>
        <div className="grid gap-4 lg:grid-rows-[auto_minmax(0,1fr)]">
          <Panel title={<>{tr('Sales cycle')}{' '}<Info id="cycle" name="sales cycle" /></>}><Cycle c={m.cycle} /></Panel>
          <Panel title={<>{tr('Cost of finding customers')}{' '}<Info id="cost" name="this cost" /></>}><Cost d={d} rm={rm} /></Panel>
        </div>
      </div>

      <div className="grid gap-4 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)]">
        <Panel title={tr('Per {0}', tr(d.series.unit))} action={<Segmented label={tr('Show as')} value={table} onChange={setTable} items={[{ id: 'chart', label: tr('Chart') }, { id: 'table', label: tr('Table') }]} />}>
          {table === 'chart' ? (<>
              <Timeline data={d.series} period={d.period} currency={currency} />
              {d.series.points.some((_, i) => isPartial(d.series, i, d.period)) && <p className="mt-1 text-xs text-fg-3">{tr('Lighter bars cover only part of a {0}.', tr(d.series.unit))}</p>}
            </>) : (<PlainTable label={tr('Leads per {0}', tr(d.series.unit))} head={[tr(d.series.unit.replace(/^./, (c) => c.toUpperCase())), tr('Discovered'), tr('Won'), tr('Revenue')]} rows={d.series.points.map((p, i) => [`${bucketLabel(tr, d.series, i, true)}${isPartial(d.series, i, d.period) ? tr(' (part)') : ''}`, num(p.discovered), num(p.won), rm(p.revenue)])} />)}
        </Panel>
        <Panel title={<>{tr('Does following up help?')}{' '}<Info id="followUps" name="this comparison" /></>}>
          {[[tr('Replied'), 'reply'], [tr('Won'), 'won']].map(([name, k]) => (
            <div key={k} className="mb-5">
              <p className="mb-2 text-xs text-fg-2">{name}</p>
              {(['with', 'without'] as const).map((g) => { const r = f[g][k as 'reply' | 'won']; return (
                <div key={g} className="mb-2 grid grid-cols-[6.5rem_minmax(0,1fr)_3.25rem] items-center gap-3 text-xs">
                  <span className="text-fg-3">{g === 'with' ? tr('Followed up') : tr('Not followed up')}</span>
                  <div className="h-3 bg-transparent"><div className="h-full rounded-r" style={{ width: `${(r.value ?? 0) * 100}%`, minWidth: r.n ? 2 : 0, background: g === 'with' ? INK.leads : '#6b6b76' }} /></div>
                  <span className="tnum text-right text-sm">{r.value === null ? <span className="text-xs text-fg-3">{tr('No data')}</span> : tr(pct(r))}</span>
                </div>); })}
            </div>
          ))}
          <p className="border-t border-line pt-3 text-xs leading-5 text-fg-3">{tr.rich('{0} contacted {1} with a completed follow-up, {2} without. {3}', <span className="tnum">{num(f.with.leads)}</span>, f.with.leads === 1 ? 'lead' : 'leads', <span className="tnum">{num(f.without.leads)}</span>, Math.min(f.with.leads, f.without.leads) < 20 ? tr('One group is still small, so do not read much into the difference yet.') : tr('A difference does not prove that following up caused it.'))}</p>
        </Panel>
      </div>

      {l.discovered > 0 && (<>
          <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
            <Panel title={<>{tr('Website status')}{' '}<Info id="website" name="website status" /></>}><Bars label={tr('Leads by website status')} total={l.discovered} rows={l.website.map((w) => ({ id: w.id, n: w.n, label: WEBSITE_STATUS[w.id].label, color: WEBSITE_STATUS[w.id].color }))} /></Panel>
            <Panel title={<>{tr('Opportunity')}{' '}<Info id="bands" name="opportunity" /></>}><Bars label={tr('Leads by opportunity')} total={l.discovered} rows={l.bands.filter((b) => b.id !== 'none' || b.n).map((b) => { const s = SCORE_BANDS.find((x) => x.id === b.id); return { id: b.id, n: b.n, label: s?.label ?? tr('Not scored yet'), color: s?.color, hatched: !s }; })} /></Panel>
            <Panel title={tr('Why leads were lost')} className="md:max-xl:col-span-2">{l.lost.length ? <Bars label={tr('Reasons for losing leads')} total={l.lost.reduce((s, x) => s + x.n, 0)} rows={l.lost.map((x) => ({ id: x.reason, label: x.reason, n: x.n, color: '#8b8ba0' }))} /> : <p className="py-6 text-center text-sm text-fg-3">{tr('None of these leads has been marked as lost.')}</p>}</Panel>
          </div>
          <div className="grid gap-4 xl:grid-cols-2">
            <Panel title={<>{tr('Industries')}{' '}<Info id="performance" name="these columns" /></>}><PerformanceTable rows={l.industries} name={industryName} what={tr('Industry')} href={(id) => `/leads?industry=${id}`} currency={currency} /></Panel>
            <Panel title={<>{tr('States')}{' '}<Info id="performance" name="these columns" /></>}><PerformanceTable rows={l.states} name={(id) => tr.stateName(id) ?? 'Not known'} what={tr('State')} href={(id) => `/leads?state=${id}`} currency={currency} /></Panel>
          </div>
        </>)}
      <p className="text-xs leading-5 text-fg-3">{tr('Days begin at midnight in Kuala Lumpur. Leads are counted by the day they were discovered and followed up to today. Money is counted by the day a deal closed.')}</p>
    </div>
  );
}

function Cycle({ c }: { c: Analytics['money']['cycle'] }) {
  const tr = useTr();
  if (c.median === null) return <p className="text-sm text-fg-3">{tr('No leads were won in this period, so there is nothing to measure yet.')}</p>;
  const max = Math.max(c.high! * 1.15, 1), at = (n: number) => `${(n / max) * 100}%`;
  return (
    <>
      <p className="text-2xl leading-9">{tr(days(c.median))} <span className="text-sm text-fg-3">{tr('median')}</span></p>
      {c.n >= 4 && (<div className="relative mt-3 h-9" aria-hidden>
          <div className="absolute inset-x-0 top-1.5 h-px bg-line-strong" />
          <div className="absolute top-0 h-3 rounded-sm bg-[#3aa57a]/35" style={{ left: at(c.low!), width: at(c.high! - c.low!), minWidth: 3 }} />
          <div className="absolute top-[-3px] h-[18px] w-0.5 bg-[#3aa57a]" style={{ left: at(c.median) }} />
          <span className="absolute top-4 text-2xs text-fg-3">{tr('Discovered')}</span><span className="tnum absolute right-0 top-4 text-2xs text-fg-3">{tr(days(max))}</span>
        </div>)}
      <p className="text-xs leading-5 text-fg-3">{tr('{0}Based on {1} {2}{3}.', c.n >= 4 && tr('The middle half took {0} to {1}. ', num(Math.round(c.low!)), tr(days(c.high!))), num(c.n), c.n === 1 ? 'win' : 'wins', c.n < 5 ? tr(', which is too few to plan with') : '')}</p>
    </>
  );
}

function Cost({ d, rm }: { d: Analytics; rm: (n: number | null) => string }) {
  const tr = useTr();
  const { cost: c, meteredUsd } = d.money;
  const { can } = useViewer();
  if (c.reason === 'filtered') return <p className="text-sm leading-5 text-fg-3">{tr('Costs are recorded for the whole workspace. Clear the filters to see them.')}</p>;
  return (
    <>
      {c.reason === null ? (<><dl className="grid grid-cols-2 gap-4">
          <div><dt className="text-xs text-fg-2">{tr('Per lead discovered')}</dt><dd className="text-xl leading-8">{c.perLead === null ? <span className="text-fg-3">{tr('No data')}</span> : c.perLead < 100 ? `RM${c.perLead.toFixed(2)}`.replace('RM', rm(0).replace('0', '')) : rm(c.perLead)}</dd></div>
          <div><dt className="text-xs text-fg-2">{tr('Per lead won')}</dt><dd className="text-xl leading-8">{c.perWon === null ? <span className="text-fg-3">{tr('No data')}</span> : rm(c.perWon)}</dd></div>
        </dl><p className="tnum mt-4 text-xs text-fg-3">{tr('{0} in this period, from the monthly cost in Settings.', rm(c.total))}</p></>) : c.reason === 'not_configured' ? <p className="text-sm leading-5 text-fg-3">{tr('Not known yet.')}{' '}{can('settings.write') ? <><Link href="/settings" className="text-fg-2 underline underline-offset-2 hover:text-fg">{tr('Enter what you spend per month in Settings')}</Link>{tr(', such as ads and staff time, to see it here.')}</> : tr('An administrator can enter the monthly spend in Settings.')}</p> : <p className="text-sm text-fg-3">{tr('No leads yet, so there is nothing to divide the cost by.')}</p>}
      {meteredUsd !== null && <p className="mt-3 flex items-baseline justify-between gap-3 border-t border-line pt-3"><Name info="metered">{tr('Metered services')}</Name><span className="tnum text-sm">US${meteredUsd.toFixed(2)}</span></p>}
    </>
  );
}

/** Every chart on the page as a table, for spreadsheets. */
function Downloads({ data: d }: { data: Analytics }) {
  const tr = useTr();
  const save = (name: string, head: string[], rows: unknown[][]) => {
    const csv = toCsv(head, rows);
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv.startsWith(BOM) ? csv : BOM + csv], { type: 'text/csv;charset=utf-8' }));
    a.download = `kode-scout-${name}-${d.period.from ?? 'start'}-to-${d.period.to}.csv`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 10_000);
  };
  const { leads: l, money: m } = d;
  const share = (r: Rate) => (r.value === null ? '' : +r.value.toFixed(4));
  const perform = (rows: Analytics['leads']['states'], name: (id: string) => string) => rows.map((r) => [name(r.id), r.leads, r.contacted, r.won, r.revenue]);
  const files: [string, () => void][] = [
    [tr('Summary'), () => save('summary', [tr('Figure'), tr('Value'), tr('Count'), tr('Out of')], [
      [tr('Leads discovered'), l.discovered], [tr('Leads verified'), l.verified], [tr('Leads qualified'), l.qualified],
      ...([[tr('Contact rate'), l.contact], [tr('Reply rate'), l.reply], [tr('Meeting rate'), l.meeting], [tr('Proposals won'), l.proposal], [tr('Closing rate'), l.closing], [tr('Reply rate, followed up'), l.followUps.with.reply], [tr('Reply rate, not followed up'), l.followUps.without.reply], [tr('Won, followed up'), l.followUps.with.won], [tr('Won, not followed up'), l.followUps.without.won]] as [string, Rate][]).map(([n, r]) => [n, share(r), r.n, r.of]),
      [tr('Revenue won'), m.revenue, m.deals], [tr('Average deal'), m.averageDeal], [tr('Open deals today, not revenue'), m.open.value, m.open.deals], [tr('Sales cycle, median days'), m.cycle.median, m.cycle.n],
      ...(m.cost.reason === null ? [[tr('Cost in period'), m.cost.total], [tr('Cost per lead'), m.cost.perLead], [tr('Cost per lead won'), m.cost.perWon]] : []), ...(m.meteredUsd === null ? [] : [[tr('Metered services, USD'), m.meteredUsd]])
    ])],
    [tr('Funnel'), () => save('funnel', [tr('Stage'), tr('Leads that reached it')], l.funnel.map((s) => [stageById[s.stage].label, s.n]))],
    [tr('Over time'), () => save('over-time', [tr('First day of {0}', tr(d.series.unit)), tr('Discovered'), tr('Won'), tr('Revenue')], d.series.points.map((p) => [p.start, p.discovered, p.won, p.revenue]))],
    [tr('Industries'), () => save('industries', [tr('Industry'), tr('Leads'), tr('Contacted'), tr('Won'), tr('Revenue')], perform(l.industries, industryName))],
    [tr('States'), () => save('states', [tr('State'), tr('Leads'), tr('Contacted'), tr('Won'), tr('Revenue')], perform(l.states, (id) => tr.stateName(id) ?? 'Not known'))],
    [tr('Services'), () => save('services', [tr('Service'), tr('Won'), tr('Revenue'), tr('Open today')], m.services.map((s) => [serviceName(s.id), s.won, s.revenue, s.open]))],
    [tr('Website status and opportunity'), () => save('distributions', [tr('Group'), tr('Value'), tr('Leads')], [...l.website.map((w) => [tr('Website status'), WEBSITE_STATUS[w.id].label, w.n]), ...l.bands.map((b) => [tr('Opportunity'), SCORE_BANDS.find((x) => x.id === b.id)?.label ?? tr('Not scored yet'), b.n]), ...l.lost.map((x) => [tr('Lost reason'), x.reason, x.n])])]
  ];
  return <Menu label={tr('Download CSV')} trigger={<span className={buttonClass('secondary')}><Download className="size-4" aria-hidden />{tr('Download CSV')}</span>}>{(close) => files.map(([label, run]) => <MenuItem key={label} onClick={() => { run(); close(); }}>{tr(label)}</MenuItem>)}</Menu>;
}
