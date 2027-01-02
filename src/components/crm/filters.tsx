'use client';
import { ArrowLeft, ChevronRight, ListFilter, Search, X } from 'lucide-react';
import { usePathname, useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useApi } from '@/lib/client';
import { STATE_NAMES } from '@/lib/format';
import { SCORE_BANDS, scoreBand, stageById, STAGES, WEBSITE_STATUS, type StageId, type WebsiteStatus } from '@/lib/stages';
import { INDUSTRIES, industryById } from '@/lib/taxonomy';
import { Button, cx, IconButton, Input } from '../ui';
import { useMembers } from './hooks';
import { sourceLabel } from './labels';
import { Option } from './pickers';
import { Popover } from './popover';
import { useTr, type RichTr } from '../i18n';

export type Filters = Record<string, string>;
export const FILTER_KEYS = ['q', 'industry', 'state', 'stage', 'website_status', 'min_score', 'max_score', 'source', 'tag', 'assigned', 'has'] as const;

/** Filters live in the address bar, so a view can be bookmarked, shared and reached with the back button. */
export function useUrlFilters(extra: readonly string[] = []) {
  const params = useSearchParams();
  const path = usePathname();
  const text = params.toString();
  const filters = useMemo(() => Object.fromEntries([...new URLSearchParams(text)].filter(([k, v]) => v && ([...FILTER_KEYS, ...extra] as string[]).includes(k))) as Filters, [text, extra]);
  const set = useCallback((next: Filters) => {
    const p = new URLSearchParams(Object.entries(next).filter(([, v]) => v !== '' && v !== undefined));
    window.history.replaceState(null, '', `${path}${p.size ? `?${p}` : ''}`);
  }, [path]);
  return [filters, set] as const;
}
export const list = (v?: string) => (v ? v.split(',') : []);
const HAS = { phone: 'Phone number', email: 'Email address', website: 'Website link', follow_up: 'Planned follow-up' } as const;

type FacetId = 'industry' | 'state' | 'stage' | 'website_status' | 'score' | 'source' | 'tag' | 'assigned' | 'has';
interface Choice { value: string; label: string; color?: string; count?: number }

function useFacets(without: FacetId[] = []) {
  const tr = useTr();
  const members = useMembers();
  const { data } = useApi<{ items: { tag: string; count: number }[]; sources: { source: string; count: number }[] }>('/api/tags');
  const all: { id: FacetId; label: string; choices: Choice[]; single?: boolean }[] = [
    { id: 'stage', label: tr('Stage'), choices: STAGES.map((s) => ({ value: s.id, label: s.label, color: s.color })) },
    { id: 'score', label: tr('Score'), choices: [], single: true },
    { id: 'industry', label: tr('Industry'), choices: INDUSTRIES.map((i) => ({ value: i.id, label: i.label.en })).sort((a, b) => a.label.localeCompare(b.label)) },
    { id: 'state', label: tr('State'), choices: Object.entries(STATE_NAMES).map(([value, label]) => ({ value, label })).sort((a, b) => a.label.localeCompare(b.label)) },
    { id: 'website_status', label: tr('Website status'), choices: Object.entries(WEBSITE_STATUS).map(([value, s]) => ({ value, label: value === 'unknown' ? tr('Not checked') : s.label, color: s.color })) },
    { id: 'assigned', label: tr('Assigned to'), single: true, choices: [{ value: 'me', label: tr('Me') }, { value: 'none', label: tr('Nobody') }, ...members.map((m) => ({ value: m.id, label: m.name }))] },
    { id: 'tag', label: tr('Tag'), choices: (data?.items ?? []).filter((t) => !t.tag.includes(',')).map((t) => ({ value: t.tag, label: t.tag, count: t.count })) },
    { id: 'has', label: tr('Has'), choices: Object.entries(HAS).map(([value, label]) => ({ value, label })) },
    { id: 'source', label: tr('Source'), choices: (data?.sources ?? []).map((s) => ({ value: s.source, label: sourceLabel(s.source), count: s.count })) }
  ];
  return all.filter((f) => !without.includes(f.id));
}

const valueOf = (f: Filters, id: FacetId) => (id === 'score' ? (f.min_score || f.max_score ? 'x' : '') : (f[id] ?? ''));
function describe(tr: RichTr, f: Filters, id: FacetId, choices: Choice[]) {
  if (id === 'score') return f.min_score && f.max_score ? tr('{0} to {1}', f.min_score, f.max_score) : f.min_score ? tr('{0} or more', f.min_score) : tr('up to {0}', f.max_score);
  const values = list(f[id]);
  const name = (v: string) => tr(choices.find((c) => c.value === v)?.label ?? (id === 'stage' ? stageById[v as StageId]?.label : id === 'industry' ? industryById.get(v)?.label.en : id === 'website_status' ? WEBSITE_STATUS[v as WebsiteStatus]?.label : id === 'source' ? sourceLabel(v) : undefined) ?? v);
  return values.length > 2 ? tr('{0} and {1} more', name(values[0]!), values.length - 1) : values.map(name).join(tr(' or '));
}

export function SearchBox({ value, onChange, placeholder, className }: { value: string; onChange: (v: string) => void; placeholder: string; className?: string }) {
  const tr = useTr();
  const [text, setText] = useState(value);
  const sent = useRef(value);
  const push = useRef(onChange);
  useEffect(() => { push.current = onChange; });
  // Follow changes made elsewhere (saved view, "clear filters") without fighting the person who is typing.
  const [seen, setSeen] = useState(value);
  if (value !== seen) { setSeen(value); if (value !== text.trim()) setText(value); }
  useEffect(() => {
    const t = setTimeout(() => { const v = text.trim(); if (v !== sent.current) { sent.current = v; push.current(v); } }, 250);
    return () => clearTimeout(t);
  }, [text]);
  useEffect(() => { sent.current = value; }, [value]);
  return (
    <span className={cx('relative block', className)}>
      <Search className="pointer-events-none absolute left-2.5 top-1/2 size-3.5 -translate-y-1/2 text-fg-3" aria-hidden />
      <Input type="search" aria-label={placeholder} placeholder={placeholder} value={text} onChange={(e) => setText(e.target.value)} className="pl-8 [&::-webkit-search-cancel-button]:hidden" />
      {text && <button type="button" aria-label={tr('Clear search')} onClick={() => setText('')} className="absolute right-1 top-1/2 flex size-6.5 -translate-y-1/2 items-center justify-center rounded text-fg-3 hover:text-fg"><X className="size-3.5" /></button>}
    </span>
  );
}

/** One "Filter" button with every facet behind it, and a removable chip for each active one. */
export function FilterBar({ filters, onChange, without }: { filters: Filters; onChange: (f: Filters) => void; without?: FacetId[] }) {
  const tr = useTr();
  const facets = useFacets(without);
  const button = useRef<HTMLSpanElement>(null);
  const [open, setOpen] = useState<FacetId | 'all' | null>(null);
  const active = facets.filter((f) => valueOf(filters, f.id));
  const clear = (id: FacetId) => onChange({ ...filters, ...(id === 'score' ? { min_score: '', max_score: '' } : { [id]: '' }) });
  return (
    <>
      <span ref={button} className="inline-flex"><Button onClick={() => setOpen(open ? null : 'all')} aria-expanded={!!open} aria-haspopup="dialog"><ListFilter className="size-3.5" />{tr('Filter')}</Button></span>
      {active.map((f) => (
        <span key={f.id} className="inline-flex h-7 max-w-full items-center rounded-md border border-line-strong bg-graphite text-xs max-md:h-9">
          <button type="button" onClick={() => setOpen(f.id)} className="flex h-full min-w-0 items-center gap-1.5 rounded-l-md pl-2 pr-1 hover:bg-slate"><span className="shrink-0 text-fg-3">{tr(f.label)}</span><span className="truncate">{describe(tr, filters, f.id, f.choices)}</span></button>
          <button type="button" aria-label={tr('Remove filter {0}', tr(f.label))} onClick={() => clear(f.id)} className="flex h-full w-6 shrink-0 items-center justify-center rounded-r-md text-fg-3 hover:bg-slate hover:text-fg max-md:w-9"><X className="size-3" /></button>
        </span>
      ))}
      {active.length > 1 && <button type="button" onClick={() => onChange({ ...Object.fromEntries(Object.entries(filters).filter(([k]) => !(FILTER_KEYS as readonly string[]).includes(k) || k === 'q')) })} className="h-7 rounded px-1.5 text-xs text-fg-3 hover:text-fg">{tr('Clear all')}</button>}
      {open && (<Popover anchor={button} onClose={() => setOpen(null)} label={tr('Filters')} className="w-72">
          {open === 'all' ? (<div className="overflow-y-auto p-1">
              {facets.map((f) => (
                <button key={f.id} type="button" onClick={() => setOpen(f.id)} className="flex min-h-8 w-full items-center gap-2 rounded px-2 text-left text-sm text-fg-2 hover:bg-steel hover:text-fg max-md:min-h-10">
                  {tr(f.label)}<span className="ml-auto max-w-32 truncate text-xs text-fg-3">{valueOf(filters, f.id) && describe(tr, filters, f.id, f.choices)}</span><ChevronRight className="size-3.5 text-fg-3" aria-hidden />
                </button>
              ))}
            </div>) : <Facet key={open} facet={facets.find((f) => f.id === open)!} filters={filters} onChange={onChange} onBack={() => setOpen('all')} onDone={() => setOpen(null)} />}
        </Popover>)}
    </>
  );
}

function Facet({ facet, filters, onChange, onBack, onDone }: { facet: ReturnType<typeof useFacets>[number]; filters: Filters; onChange: (f: Filters) => void; onBack: () => void; onDone: () => void }) {
  const tr = useTr();
  const [q, setQ] = useState('');
  const chosen = list(filters[facet.id]);
  const toggle = (v: string) => {
    if (facet.single) { onChange({ ...filters, [facet.id]: chosen.includes(v) ? '' : v }); return onDone(); }
    onChange({ ...filters, [facet.id]: (chosen.includes(v) ? chosen.filter((c) => c !== v) : [...chosen, v]).join(',') });
  };
  const shown = facet.choices.filter((c) => c.label.toLowerCase().includes(q.trim().toLowerCase()));
  return (
    <>
      <div className="flex items-center gap-1 border-b border-line p-1">
        <IconButton label={tr('All filters')} onClick={onBack} className="size-7"><ArrowLeft /></IconButton>
        {facet.choices.length > 8 ? <input autoFocus aria-label={tr('Search {0}', tr(facet.label.toLowerCase()))} placeholder={tr(facet.label)} value={q} onChange={(e) => setQ(e.target.value)} className="h-7 min-w-0 flex-1 bg-transparent text-sm outline-none placeholder:text-fg-3 max-md:text-base" /> : <span className="text-sm font-medium">{tr(facet.label)}</span>}
      </div>
      {facet.id === 'score' ? <ScoreFacet filters={filters} onChange={onChange} /> : (<div className="overflow-y-auto p-1">
          {shown.map((c) => <Option key={c.value} checked={chosen.includes(c.value)} onClick={() => toggle(c.value)} count={c.count}>{c.color && <span className="size-1.5 shrink-0 rounded-full" style={{ background: c.color }} aria-hidden />}<span className="truncate">{tr(c.label)}</span></Option>)}
          {!shown.length && <p className="px-2 py-3 text-sm text-fg-3">{facet.choices.length ? tr('No match.') : facet.id === 'tag' ? tr('No lead has a tag yet.') : tr('Nothing to choose from yet.')}</p>}
        </div>)}
    </>
  );
}

function ScoreFacet({ filters, onChange }: { filters: Filters; onChange: (f: Filters) => void }) {
  const tr = useTr();
  const clean = (v: string) => (v === '' ? '' : String(Math.max(0, Math.min(100, Math.round(Number(v) || 0)))));
  return (
    <div className="p-1">
      {SCORE_BANDS.slice(0, 4).map((b) => (
        <Option key={b.id} checked={filters.min_score === String(b.min) && !filters.max_score} onClick={() => onChange({ ...filters, max_score: '', min_score: filters.min_score === String(b.min) ? '' : String(b.min) })}>
          <span className="tnum w-12 shrink-0" style={{ color: scoreBand(b.min).color }}>{b.min}+</span>{tr(b.label)}{b.min < 85 && tr(' and up')}
        </Option>
      ))}
      <div className="mt-1 flex items-center gap-2 border-t border-line p-2 text-xs text-fg-3">
        {tr.rich('From {0}to', <Input aria-label={tr('Lowest score')} type="number" min={0} max={100} value={filters.min_score ?? ''} onChange={(e) => onChange({ ...filters, min_score: clean(e.target.value) })} className="tnum h-7 px-1.5" />)}{' '}<Input aria-label={tr('Highest score')} type="number" min={0} max={100} value={filters.max_score ?? ''} onChange={(e) => onChange({ ...filters, max_score: clean(e.target.value) })} className="tnum h-7 px-1.5" />
      </div>
    </div>
  );
}
