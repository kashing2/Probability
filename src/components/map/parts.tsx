'use client';
import { Check, ChevronDown, Search, X } from 'lucide-react';
import { useEffect, useId, useRef, useState } from 'react';
import { useApi } from '@/lib/client';
import { stateName } from '@/lib/format';
import { MARKER_IDS, MARKERS, PLACE_KIND, PRESENCE, PRESENCE_IDS, type MarkerClass, type PlaceHit, type Presence } from '@/lib/geo';
import { cx, Spinner } from '../ui';
import { useTr } from '../i18n';

/** The marker as drawn on the map, for lists and the legend. */
export function MarkerGlyph({ cls, className }: { cls: MarkerClass; className?: string }) {
  const m = MARKERS[cls];
  return (
    <svg viewBox="0 0 16 16" className={cx('size-3.5 shrink-0', className)} aria-hidden>
      {m.shape === 'diamond' ? <path d="M8 1 15 8 8 15 1 8Z" fill={m.color} /> : m.shape === 'square' ? <rect x="2" y="2" width="12" height="12" rx="2" fill={m.color} />
        : m.shape === 'ring' ? <circle cx="8" cy="8" r="5" fill="none" stroke={m.color} strokeWidth="2.6" /> : <circle cx="8" cy="8" r="6.2" fill={m.color} />}
    </svg>
  );
}
export const PresenceDot = ({ presence }: { presence: Presence }) => (
  <span aria-hidden className="inline-block size-2.5 shrink-0 rounded-full" style={presence === 'website' ? { border: '2px solid #7b8aa3' } : { background: PRESENCE[presence].color }} />
);

export function Legend({ leads, listings, density }: { leads: boolean; listings: boolean; /** Listings are drawn as counts, not dots. */ density: boolean }) {
  const tr = useTr();
  const [open, setOpen] = useState(false);
  if (!leads && !listings) return null;
  return (
    <div className="pointer-events-auto max-w-[17rem] rounded-lg border border-line-strong bg-coal text-xs">
      <button type="button" aria-expanded={open} onClick={() => setOpen((o) => !o)} className="flex h-8 w-full items-center gap-2 px-2.5 text-fg-2 hover:text-fg max-md:h-10">
        <span className="flex gap-1">{leads ? MARKER_IDS.map((k) => <MarkerGlyph key={k} cls={k} className="size-3" />) : PRESENCE_IDS.map((k) => <PresenceDot key={k} presence={k} />)}</span>
        {tr('Legend')}{' '}<ChevronDown className={cx('ml-auto size-3.5 transition-transform', open ? '' : 'rotate-180')} aria-hidden />
      </button>
      {open && (<div className="space-y-3 border-t border-line p-2.5">
          {leads && (<ul className="space-y-1.5" aria-label={tr('My leads')}>
              {MARKER_IDS.map((k) => (
                <li key={k} className="flex items-start gap-2"><MarkerGlyph cls={k} className="mt-px" /><span className="leading-4 text-fg">{tr(MARKERS[k].label)}<span className="block text-2xs text-fg-3">{tr(MARKERS[k].hint)}</span></span></li>
              ))}
              <li className="flex items-start gap-2"><span aria-hidden className="mt-px size-3.5 shrink-0 rounded-full border border-dashed border-[#e6c37a]" /><span className="leading-4 text-fg">{tr('Sample data')}<span className="block text-2xs text-fg-3">{tr('Invented for demonstration')}</span></span></li>
            </ul>)}
          {listings && (density ? (<div aria-label={tr('Open listings')}>
              <div className="flex items-center gap-1.5" aria-hidden>{[['#3a5f92', 4], ['#6b9bd6', 6], ['#b5d2f5', 8], ['#f2f7ff', 10]].map(([c, s]) => <span key={c} className="rounded-full" style={{ background: c, width: s, height: s }} />)}</div>
              <p className="mt-1 leading-4 text-fg">{tr('Open listings')}<span className="block text-2xs text-fg-3">{tr('Brighter means more businesses. Zoom in to see each one.')}</span></p>
            </div>) : (<ul className="space-y-1.5" aria-label={tr('Open listings by web presence')}>
              {PRESENCE_IDS.map((k) => <li key={k} className="flex items-center gap-2 text-fg"><PresenceDot presence={k} />{tr(PRESENCE[k].label)}</li>)}
              <li className="text-2xs leading-4 text-fg-3">{tr('What the source lists for each business. None listed does not prove there is no website.')}</li>
            </ul>))}
        </div>)}
    </div>
  );
}

const where = (h: PlaceHit) => [PLACE_KIND[h.subtype] ?? 'Place', h.subtype === 'region' ? null : stateName(h.state)];
const also = (h: PlaceHit) => [...new Set([h.name_en, h.name_zh])].filter((n) => n && n !== h.name).join(' ');

/** Type-ahead over states, districts, towns and neighbourhoods in English, Malay and Chinese. */
export function PlaceSearch({ onPick, placeholder = 'State, district or town', label = 'Find a place', className, value, onClear }: { onPick: (h: PlaceHit) => void; placeholder?: string; label?: string; className?: string; /** Shown when the box is idle. */ value?: string; onClear?: () => void }) {
  const tr = useTr();
  const [text, setText] = useState('');
  const [query, setQuery] = useState('');
  const [open, setOpen] = useState(false);
  const [at, setAt] = useState(0);
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => { const t = setTimeout(() => { setQuery(text.trim()); setAt(0); }, 160); return () => clearTimeout(t); }, [text]);
  const { data, isLoading } = useApi<{ items: PlaceHit[] }>(query ? `/api/geo/search?q=${encodeURIComponent(query)}` : null);
  const items = query && text ? (data?.items ?? []) : [];
  const choose = (h: PlaceHit) => { onPick(h); setText(''); setOpen(false); input.current?.blur(); };
  return (
    <div className={cx('relative', className)} onBlur={(e) => !e.currentTarget.contains(e.relatedTarget) && setOpen(false)}>
      <Search className="pointer-events-none absolute left-2.5 top-1/2 size-3.5 -translate-y-1/2 text-fg-3" aria-hidden />
      <input ref={input} role="combobox" aria-label={tr(label)} aria-expanded={open && !!query} aria-controls={id} aria-autocomplete="list" aria-activedescendant={open && items[at] ? `${id}-${at}` : undefined}
        value={open || text ? text : (value ?? '')} placeholder={tr(placeholder)} autoComplete="off" spellCheck={false}
        onFocus={() => setOpen(true)} onChange={(e) => { setText(e.target.value); setOpen(true); }}
        onKeyDown={(e) => {
          if (e.key === 'ArrowDown') { e.preventDefault(); setAt((n) => Math.min(n + 1, items.length - 1)); }
          else if (e.key === 'ArrowUp') { e.preventDefault(); setAt((n) => Math.max(n - 1, 0)); }
          else if (e.key === 'Enter' && items[at]) { e.preventDefault(); choose(items[at]); }
          else if (e.key === 'Escape') { setText(''); setOpen(false); input.current?.blur(); }
        }}
        className="h-9 w-full rounded-md border border-line-strong bg-slate pl-8 pr-8 text-sm placeholder:text-fg-3 hover:border-[#45454f] focus:border-violet-hi focus:outline-none max-md:h-11 max-md:text-base" />
      {isLoading && text ? <Spinner className="absolute right-2.5 top-1/2 -mt-[7px] text-fg-3" /> : (text || (value && onClear)) && (<button type="button" aria-label={tr('Clear search')} onClick={() => { setText(''); onClear?.(); }} className="absolute right-1 top-1/2 flex size-7 -translate-y-1/2 items-center justify-center text-fg-3 hover:text-fg"><X className="size-3.5" /></button>)}
      {open && !!query && !!text && (<ul id={id} role="listbox" aria-label={tr('Places')} className="absolute inset-x-0 top-full z-40 mt-1 max-h-80 overflow-y-auto rounded-lg border border-line-strong bg-graphite p-1 shadow-2xl shadow-black">
          {items.map((h, i) => (
            <li key={h.id} id={`${id}-${i}`} role="option" aria-selected={i === at} onMouseDown={(e) => e.preventDefault()} onClick={() => choose(h)} onMouseEnter={() => setAt(i)}
              className={cx('flex cursor-pointer items-baseline gap-2 rounded px-2 py-1.5 text-sm max-md:py-2.5', i === at && 'bg-steel')}>
              <span className="min-w-0 truncate">{h.name}</span>
              {also(h) && <span className="min-w-0 truncate text-xs text-fg-3">{also(h)}</span>}
              <span className="ml-auto shrink-0 text-xs text-fg-3">{tr.list(where(h))}</span>
            </li>
          ))}
          {!items.length && !isLoading && <li className="px-2 py-2 text-sm text-fg-3">{tr('No place with that name. Try the town or district.')}</li>}
        </ul>)}
    </div>
  );
}

/** A toggle that reads as one row: a mark, a name and how many. */
export function LayerSwitch({ on, onChange, label, detail, children }: { on: boolean; onChange: (v: boolean) => void; label: string; detail?: React.ReactNode; children?: React.ReactNode }) {
  const tr = useTr();
  return (
    <button type="button" role="switch" aria-checked={on} onClick={() => onChange(!on)} className={cx('flex h-9 w-full items-center gap-2.5 rounded-md px-2 text-left text-sm transition-colors hover:bg-slate max-md:h-11', on ? 'text-fg' : 'text-fg-3')}>
      <span className={cx('flex size-4 shrink-0 items-center justify-center rounded border', on ? 'border-violet bg-violet text-white' : 'border-line-strong')}>{on && <Check className="size-3" strokeWidth={3} aria-hidden />}</span>
      {tr(label)}{children}
      <span className="tnum ml-auto text-xs text-fg-3">{detail}</span>
    </button>
  );
}
