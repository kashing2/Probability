'use client';
import { MapPin, X } from 'lucide-react';
import { useEffect, useId, useRef, useState } from 'react';
import { useApi } from '@/lib/client';
import { PRESENCE_LABEL, type Criteria, type PlaceRef, type Presence } from '@/lib/query';
import { INDUSTRIES, industryById, tradeById, TRADES } from '@/lib/taxonomy';
import { Checkbox, cx, Field, Input, Select } from '../ui';
import { useTr } from '../i18n';

const KIND: Record<string, string> = { region: 'State', county: 'District', locality: 'Town', macrohood: 'Area', neighborhood: 'Neighbourhood', microhood: 'Neighbourhood' };

/** Type-ahead over the country's real place names. */
export function PlacePicker({ id, value, onChange }: { id: string; value: PlaceRef | null; onChange: (p: PlaceRef | null) => void }) {
  const tr = useTr();
  const [text, setText] = useState('');
  const [term, setTerm] = useState('');
  const [open, setOpen] = useState(false);
  const [at, setAt] = useState(0);
  const list = useId();
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => { const t = setTimeout(() => setTerm(text.trim()), 160); return () => clearTimeout(t); }, [text]);
  useEffect(() => {
    const away = (e: MouseEvent) => !box.current?.contains(e.target as Node) && setOpen(false);
    document.addEventListener('mousedown', away);
    return () => document.removeEventListener('mousedown', away);
  }, []);
  const { data } = useApi<{ items: PlaceRef[] }>(term.length > 1 ? `/api/discover/places?q=${encodeURIComponent(term)}` : null);
  const items = open && term ? (data?.items ?? []) : [];
  const pick = (p: PlaceRef) => { onChange({ id: p.id, name: p.name, subtype: p.subtype, state: p.state }); setText(''); setOpen(false); };
  if (value)
    return (
      <span className="flex h-8.5 items-center gap-2 rounded-md border border-line-strong bg-slate pl-2.5 pr-1 text-sm">
        <MapPin className="size-3.5 shrink-0 text-fg-3" aria-hidden />
        <span id={id} className="min-w-0 flex-1 truncate">{value.name}{value.subtype !== 'region' && value.state ? <span className="text-fg-3">, {tr.stateName(value.state)}</span> : null}</span>
        <button type="button" aria-label={tr('Remove {0}', value.name)} onClick={() => onChange(null)} className="flex size-7 items-center justify-center rounded text-fg-3 hover:text-fg"><X className="size-3.5" /></button>
      </span>
    );
  return (
    <div ref={box} className="relative">
      <Input id={id} role="combobox" aria-expanded={!!items.length} aria-controls={list} aria-autocomplete="list" aria-activedescendant={items.length ? `${list}-${at}` : undefined} autoComplete="off" placeholder={tr('Anywhere in Malaysia')} value={text}
        onFocus={() => setOpen(true)} onChange={(e) => { setText(e.target.value); setOpen(true); setAt(0); }}
        onKeyDown={(e) => {
          if (!items.length) return;
          if (e.key === 'ArrowDown') { e.preventDefault(); setAt((n) => (n + 1) % items.length); }
          if (e.key === 'ArrowUp') { e.preventDefault(); setAt((n) => (n - 1 + items.length) % items.length); }
          if (e.key === 'Enter') { e.preventDefault(); pick(items[at]!); }
          if (e.key === 'Escape') setOpen(false);
        }} />
      {!!items.length && (<ul id={list} role="listbox" className="absolute inset-x-0 top-full z-40 mt-1 max-h-72 min-w-56 overflow-y-auto rounded-lg border border-line-strong bg-graphite p-1 shadow-2xl shadow-black">
          {items.map((p, k) => (
            <li key={p.id} id={`${list}-${k}`} role="option" aria-selected={k === at} onMouseDown={(e) => { e.preventDefault(); pick(p); }} onMouseEnter={() => setAt(k)}
              className={cx('flex cursor-pointer items-baseline justify-between gap-3 rounded px-2 py-1.5 text-sm', k === at ? 'bg-steel text-fg' : 'text-fg-2')}>
              <span className="truncate">{p.name}</span><span className="shrink-0 text-xs text-fg-3">{[KIND[p.subtype], p.subtype === 'region' ? null : tr.stateName(p.state)].filter(Boolean).join(tr(', '))}</span>
            </li>
          ))}
        </ul>)}
    </div>
  );
}

/** What the search was understood as. Every part can be changed; changing one runs the search again. */
export function CriteriaBar({ value, onChange, expanded }: { value: Criteria; onChange: (c: Criteria) => void; /** Always show every field, for use inside a form. */ expanded?: boolean }) {
  const tr = useTr();
  const set = (patch: Partial<Criteria>) => onChange({ ...value, ...patch });
  // One list holds broad industries and the narrower trades under them.
  const add = (v: string) => {
    const [kind, id] = v.split(':') as ['i' | 't', string];
    if (kind === 'i') set({ industries: [...new Set([...value.industries, id])], trades: value.trades.filter((t) => tradeById.get(t)?.industry !== id) });
    else set({ trades: [...new Set([...value.trades, id])], industries: [...new Set([...value.industries, tradeById.get(id)!.industry])] });
  };
  const remove = (id: string) => (tradeById.has(id) && value.trades.includes(id)
    ? set({ trades: value.trades.filter((t) => t !== id), industries: value.industries.filter((i) => i !== tradeById.get(id)!.industry || value.trades.some((t) => t !== id && tradeById.get(t)?.industry === i)) })
    : set({ industries: value.industries.filter((i) => i !== id) }));
  const narrowed = new Set(value.trades.map((t) => tradeById.get(t)?.industry));
  const chips = [...value.trades.map((t) => ({ id: t, label: tradeById.get(t)!.label })), ...value.industries.filter((i) => !narrowed.has(i)).map((i) => ({ id: i, label: industryById.get(i)!.label.en }))];
  const [open, setOpen] = useState(false);
  const summary = [tr.list(chips.map((c) => c.label)) || tr('Any business'), tr(value.place?.name ?? 'Malaysia'), value.presence === 'any' ? null : tr(PRESENCE_LABEL[value.presence]), value.keyword && `"${value.keyword}"`].filter(Boolean).join(' · ');
  return (
    <div className="panel">
      <button type="button" hidden={expanded} aria-expanded={open} onClick={() => setOpen((o) => !o)} className="flex [&[hidden]]:hidden min-h-11 w-full items-center justify-between gap-3 px-4 py-2 text-left text-sm md:hidden">
        <span className="min-w-0 truncate">{summary}</span><span className="shrink-0 text-violet-soft">{open ? tr('Hide filters') : tr('Edit filters')}</span>
      </button>
      <div className={cx('p-4 max-md:border-t max-md:border-line', !open && !expanded && 'max-md:hidden')}>
      <div className={cx('grid gap-4', expanded ? 'sm:grid-cols-2' : 'md:grid-cols-[minmax(0,1.5fr)_minmax(0,1.1fr)_minmax(0,1fr)_minmax(0,1fr)]')}>
        <Field label={tr('Kind of business')}>
          {(id) => (
            <>
              <Select id={id} value="" onChange={(e) => e.target.value && add(e.target.value)}>
                <option value="">{chips.length ? tr('Add another kind') : tr('Any we can serve')}</option>
                {INDUSTRIES.map((x) => (
                  <optgroup key={x.id} label={tr(x.label.en)}>
                    <option value={`i:${x.id}`}>{TRADES.some((t) => t.industry === x.id) ? tr('All: {0}', tr(x.label.en)) : tr(x.label.en)}</option>
                    {TRADES.filter((t) => t.industry === x.id).map((t) => <option key={t.id} value={`t:${t.id}`}>{tr(t.label)}</option>)}
                  </optgroup>
                ))}
              </Select>
              {!!chips.length && (<ul className="flex flex-wrap gap-1.5">
                  {chips.map((c) => (
                    <li key={c.id} className="inline-flex h-7 items-center rounded bg-slate pl-2 text-xs text-fg-2">{tr(c.label)}
                      <button type="button" aria-label={tr('Remove {0}', tr(c.label))} onClick={() => remove(c.id)} className="flex size-7 items-center justify-center text-fg-3 hover:text-fg"><X className="size-3" /></button>
                    </li>
                  ))}
                </ul>)}
            </>
          )}
        </Field>
        <Field label={tr('Where')}>{(id) => <PlacePicker id={id} value={value.place} onChange={(place) => set({ place })} />}</Field>
        <Field label={tr('Website')}>
          {(id) => <Select id={id} value={value.presence} onChange={(e) => set({ presence: e.target.value as Presence })}>{Object.entries(PRESENCE_LABEL).map(([k, l]) => <option key={k} value={k}>{tr(l)}</option>)}</Select>}
        </Field>
        <Field label={tr('Name contains')}>
          {(id) => <Input id={id} key={value.keyword} defaultValue={value.keyword} maxLength={80} placeholder={tr('Any name')} onBlur={(e) => e.target.value.trim() !== value.keyword && set({ keyword: e.target.value.trim() })} onKeyDown={(e) => e.key === 'Enter' && e.currentTarget.blur()} />}
        </Field>
      </div>
      <div className="mt-3 flex flex-wrap gap-x-5 gap-y-2">
        <Checkbox label={tr('Has a phone or email')} checked={value.contactable} onChange={(e) => set({ contactable: e.target.checked })} />
        <Checkbox label={tr('Include chain branches')} checked={value.includeChains} onChange={(e) => set({ includeChains: e.target.checked })} />
      </div>
      </div>
    </div>
  );
}
