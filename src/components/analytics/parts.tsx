'use client';
import { Info as InfoIcon } from 'lucide-react';
import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { DEFINITIONS, SMALL_SAMPLE, type MetricId, type Rate } from '@/lib/analytics';
import { num } from '@/lib/format';
import { cx } from '../ui';
import { useTr } from '../i18n';

/** Solid blue: leads. Solid green: won. Hatched grey: not certain yet. The same everywhere on the page. Blue and green were checked for colour blindness on the panel colour. */
export const INK = { leads: '#4f93dd', won: '#3aa57a' } as const;
export const HATCH = 'repeating-linear-gradient(135deg, #85858f 0 1.5px, transparent 1.5px 6px)';

export const pct = (r: Rate) => (r.value === null ? 'No data' : `${r.value > 0 && r.value < 0.1 ? (r.value * 100).toFixed(1) : Math.round(r.value * 100)}%`);
export const isSmall = (r: Rate) => r.of > 0 && r.of < SMALL_SAMPLE;

export function useWidth<T extends HTMLElement>() {
  const ref = useRef<T>(null);
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const o = new ResizeObserver(([e]) => setWidth(Math.round(e!.contentRect.width)));
    o.observe(el);
    return () => o.disconnect();
  }, []);
  return [ref, width] as const;
}

/** What a number means, on hover, focus or tap. Placed by hand so that it never leaves a phone screen. */
export function Info({ id, name }: { id: MetricId; name: string }) {
  const tr = useTr();
  const tip = useId();
  const btn = useRef<HTMLButtonElement>(null);
  const [at, setAt] = useState<{ left: number; top: number; up: boolean } | null>(null);
  const show = () => {
    const r = btn.current!.getBoundingClientRect();
    const up = r.bottom > innerHeight - 190;
    setAt({ left: Math.max(12, Math.min(r.left - 12, innerWidth - 292)), top: up ? r.top - 6 : r.bottom + 6, up });
  };
  useEffect(() => {
    if (!at) return;
    const hide = () => setAt(null);
    const key = (e: KeyboardEvent) => e.key === 'Escape' && hide();
    addEventListener('scroll', hide, true);
    addEventListener('keydown', key);
    return () => { removeEventListener('scroll', hide, true); removeEventListener('keydown', key); };
  }, [at]);
  return (
    <span className="inline-flex align-middle" onPointerEnter={(e) => e.pointerType === 'mouse' && show()} onPointerLeave={(e) => e.pointerType === 'mouse' && setAt(null)}>
      <button ref={btn} type="button" aria-label={tr('What {0} means', tr(name))} aria-describedby={at ? tip : undefined} onFocus={show} onBlur={() => setAt(null)} onClick={show} className="-m-1.5 inline-flex p-2 text-fg-3 hover:text-fg max-md:-m-3 max-md:p-3.5"><InfoIcon className="size-3" aria-hidden /></button>
      {at && <span id={tip} role="tooltip" style={{ left: at.left, top: at.top }} className={cx('fixed z-50 w-70 rounded-lg border border-line-strong bg-slate px-3 py-2 text-left text-xs font-normal leading-[1.125rem] text-fg-2 shadow-2xl shadow-black', at.up && '-translate-y-full')}>{tr(DEFINITIONS[id])}</span>}
    </span>
  );
}

export const Name = ({ children, info, className }: { children: string; info: MetricId; className?: string }) => <span className={cx('text-xs text-fg-2', className)}>{children} <Info id={info} name={children.toLowerCase()} /></span>;

export const Parts = ({ rate: r, unit = '' }: { rate: Rate; unit?: string }) => {
  const tr = useTr();
  return (
  <span className="tnum text-xs text-fg-3">{r.of ? <>{tr('{0} of {1}{2}', num(r.n), num(r.of), unit && ` ${unit}`)}</> : tr('No {0} yet', tr(unit || 'leads'))}{isSmall(r) && <span className="block text-2xs text-warn">{tr('Small sample')}</span>}</span>
);
};

/** One bar per row on a shared scale, with its name and number written out, so colour is never the only key. */
export function Bars({ rows, total, label, format = num }: { rows: { id: string; label: string; n: number; color?: string; hatched?: boolean; note?: ReactNode }[]; total?: number; label: string; format?: (n: number) => string }) {
  const tr = useTr();
  const max = Math.max(1, ...rows.map((r) => r.n));
  return (
    <ul aria-label={tr(label)} className="space-y-3">
      {rows.map((r) => (
        <li key={r.id}>
          <div className="mb-1.5 flex items-baseline justify-between gap-3 text-xs"><span className="min-w-0 truncate text-fg-2">{tr(r.label)}</span><span className="tnum shrink-0 text-fg">{format(r.n)}{total ? <span className="ml-2 inline-block w-8 text-right text-fg-3">{Math.round((r.n / total) * 100)}%</span> : null}{r.note}</span></div>
          <div className="h-2 rounded-r bg-slate"><div className={cx('h-full rounded-r transition-[width] duration-300', r.hatched && 'border border-fg-3')} style={{ width: `${(r.n / max) * 100}%`, minWidth: r.n ? 2 : 0, background: r.hatched ? HATCH : (r.color ?? INK.leads) }} /></div>
        </li>
      ))}
    </ul>
  );
}
