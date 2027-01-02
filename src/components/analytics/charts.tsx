'use client';
import { useState } from 'react';
import type { Analytics } from '@/lib/analytics';
import { addDays, addMonths } from '@/lib/dates';
import { num } from '@/lib/format';
import { stageById } from '@/lib/stages';
import { cx } from '../ui';
import { INK, useWidth } from './parts';
import { useTr, type RichTr } from '../i18n';

const share = (a: number, b: number) => (b ? `${Math.round((a / b) * 100)}%` : 'n/a');
const Tip = ({ x, width, y = 0, children }: { x: number; width: number; y?: number; children: React.ReactNode }) => (
  <div aria-hidden className="pointer-events-none absolute z-10 w-44 rounded-lg border border-line-strong bg-slate px-3 py-2 text-xs text-fg-2 shadow-2xl shadow-black" style={{ left: Math.max(0, Math.min(x, width - 176)), top: y }}>{children}</div>
);

/** How far the leads of the period got. Bars carry the numbers; the shading between them shows where leads drop out. */
export function Funnel({ steps }: { steps: Analytics['leads']['funnel'] }) {
  const tr = useTr();
  const [ref, width] = useWidth<HTMLDivElement>();
  const [on, setOn] = useState<number | null>(null);
  const top = steps[0]!.n || 1;
  const wide = width >= 760;
  const H = 232, base = H - 1, bar = 24, col = width / steps.length;
  const h = (n: number) => (n ? Math.max(2, (n / top) * (H - 34)) : 0);
  const color = (i: number) => (i === steps.length - 1 ? INK.won : INK.leads);
  const say = (i: number) => tr('{0}: {1}, {2} of all{3}', tr(stageById[steps[i]!.stage].label), num(steps[i]!.n), share(steps[i]!.n, steps[0]!.n), i && steps[i - 1]!.n ? tr(', {0} of the stage before', share(steps[i]!.n, steps[i - 1]!.n)) : '');
  return (
    <div ref={ref} className="relative min-h-64">
      {width > 0 && !wide && (<ol className="space-y-2.5">
          {steps.map((s, i) => (
            <li key={s.stage}>
              <div className="mb-1 flex items-baseline justify-between text-xs"><span className="text-fg-2">{tr(stageById[s.stage].label)}</span><span className="tnum"><span className="text-sm text-fg">{num(s.n)}</span><span className="ml-2 inline-block w-9 text-right text-fg-3">{i && steps[i - 1]!.n ? tr(share(s.n, steps[i - 1]!.n)) : ''}</span></span></div>
              <div className="h-2.5"><div className="h-full rounded-r" style={{ width: `${(s.n / top) * 100}%`, minWidth: s.n ? 2 : 0, background: color(i) }} /></div>
            </li>
          ))}
          <li className="pt-1 text-2xs text-fg-3">{tr('The percentage compares each stage with the one before it.')}</li>
        </ol>)}
      {wide && (<>
          <svg width={width} height={H} aria-hidden className="block overflow-visible">
            {steps.map((s, i) => { const a = h(s.n), b = i < steps.length - 1 ? h(steps[i + 1]!.n) : 0, x = i * col; return i < steps.length - 1 && s.n > 0 && <path key={s.stage} d={`M${x + bar + 2} ${base} V${base - a} L${x + col - 2} ${base - b} V${base} Z`} fill={INK.leads} opacity={on === i || on === i + 1 ? 0.2 : 0.11} className="transition-opacity" />; })}
            <line x1={0} x2={width} y1={base + 0.5} y2={base + 0.5} stroke="var(--color-line-strong)" />
            {steps.map((s, i) => { const a = h(s.n), r = Math.min(4, a); return a > 0 && <path key={s.stage} d={`M${i * col} ${base} v${-(a - r)} q0 ${-r} ${r} ${-r} h${bar - 2 * r} q${r} 0 ${r} ${r} v${a - r} z`} fill={color(i)} opacity={on === null || on === i ? 1 : 0.6} className="transition-opacity" />; })}
            {steps.map((s, i) => <text key={s.stage} x={i * col} y={base - h(s.n) - 9} fill="var(--color-fg)" fontSize={i === 0 || i === steps.length - 1 ? 20 : 15} fontWeight={500}>{num(s.n)}</text>)}
          </svg>
          <ol className="absolute inset-0 flex" aria-label={tr('Leads that reached each stage')}>
            {steps.map((s, i) => <li key={s.stage} tabIndex={0} aria-label={say(i)} onPointerEnter={() => setOn(i)} onPointerLeave={() => setOn(null)} onFocus={() => setOn(i)} onBlur={() => setOn(null)} style={{ width: col }} />)}
          </ol>
          <div aria-hidden className="mt-2.5 flex">
            {steps.map((s, i) => <div key={s.stage} style={{ width: col }} className="pr-2"><p className={cx('text-xs leading-4', on === i ? 'text-fg' : 'text-fg-2')}>{tr(stageById[s.stage].label)}</p>{i > 0 && steps[i - 1]!.n > 0 && <p className="tnum mt-0.5 text-2xs text-fg-3">{tr('{0} of the last', tr(share(s.n, steps[i - 1]!.n)))}</p>}</div>)}
          </div>
          {on !== null && (<Tip x={on * col + bar + 10} width={width} y={8}>
              <p className="tnum text-base text-fg">{num(steps[on]!.n)} <span className="text-xs text-fg-2">{tr(stageById[steps[on]!.stage].label)}</span></p>
              <p className="tnum mt-1">{tr('{0} of all discovered', tr(share(steps[on]!.n, steps[0]!.n)))}</p>
              {on > 0 && steps[on - 1]!.n > 0 && <p className="tnum">{tr('{0} did not get here from {1}', num(steps[on - 1]!.n - steps[on]!.n), tr(stageById[steps[on - 1]!.stage].label))}</p>}
            </Tip>)}
        </>)}
    </div>
  );
}

/** Whole numbers only: there is no such thing as half a lead. */
function ticks(max: number) {
  const step = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000, 10000, 25000, 50000, 100000].find((s) => max / s <= 3) ?? Math.ceil(max / 3);
  return Array.from({ length: Math.max(1, Math.ceil(max / step)) }, (_, i) => (i + 1) * step);
}

type Series = Analytics['series'];
export function bucketLabel(tr: RichTr, s: Series, i: number, long = false) {
  const { start } = s.points[i]!;
  if (s.unit === 'month') return tr.dayLabel(start, { month: long ? 'long' : 'short', ...(long || start.slice(5, 7) === '01' ? { year: 'numeric' } : {}) });
  if (s.unit === 'week' && long) return tr('{0} to {1}', tr.dayLabel(start, { day: 'numeric', month: 'short' }), tr.dayLabel(addDays(start, 6), { day: 'numeric', month: 'short', year: 'numeric' }));
  return tr.dayLabel(start, { day: 'numeric', month: 'short', ...(long ? { weekday: 'short', year: 'numeric' } : {}) });
}
/** The first and last bucket can stick out of the chosen period, which makes them look low. */
export function isPartial(s: Series, i: number, period: Analytics['period']) {
  const { start } = s.points[i]!;
  const end = s.unit === 'day' ? start : s.unit === 'week' ? addDays(start, 6) : addDays(addMonths(start, 1), -1);
  return start < period.from! || end > period.to;
}

/** Two small charts on one time axis. Wins are far fewer than discoveries, so each has its own scale and its own plot. */
export function Timeline({ data: s, period, currency }: { data: Series; period: Analytics['period']; currency: string }) {
  const tr = useTr();
  const [ref, width] = useWidth<HTMLDivElement>();
  const [on, setOn] = useState<number | null>(null);
  const n = s.points.length;
  const left = 34, plot = Math.max(1, width - left), col = plot / n, bar = Math.min(24, Math.max(1.5, col - Math.min(6, Math.max(1, col * 0.25))));
  const every = Math.ceil(n / Math.max(1, Math.floor(plot / 64)));
  const panes = [{ key: 'discovered', label: tr('Leads discovered'), color: INK.leads, y: 24, h: 118 }, { key: 'won', label: tr('Leads won'), color: INK.won, y: 184, h: 66 }] as const;
  const bottom = 250;
  const move = (e: React.PointerEvent) => { const x = e.clientX - ref.current!.getBoundingClientRect().left - left; setOn(x < 0 ? null : Math.min(n - 1, Math.floor(x / col))); };
  const key = (e: React.KeyboardEvent) => {
    const d = { ArrowRight: 1, ArrowLeft: -1, Home: -n, End: n }[e.key];
    if (d === undefined) return;
    e.preventDefault();
    setOn((i) => Math.max(0, Math.min(n - 1, (i ?? (d > 0 ? -1 : n)) + d)));
  };
  const p = on === null ? null : s.points[on];
  return (
    <div ref={ref} tabIndex={0} role="group" aria-label={tr('Leads discovered and won per {0}. Use the arrow keys to read each {1}.', tr(s.unit), tr(s.unit))} onKeyDown={key} onBlur={() => setOn(null)} onPointerMove={move} onPointerDown={move} onPointerLeave={(e) => e.pointerType === 'mouse' && setOn(null)} className="relative touch-pan-y" style={{ height: bottom + 24 }}>
      {width > 0 && (<svg width={width} height={bottom + 24} aria-hidden className="block">
          {on !== null && <rect x={left + on * col} y={panes[0].y} width={col} height={bottom - panes[0].y} fill="var(--color-slate)" />}
          {panes.map((c) => {
            const t = ticks(Math.max(1, ...s.points.map((x) => x[c.key]))), top = t.at(-1)!;
            return (
              <g key={c.key}>
                <text x={0} y={c.y - 12} fill="var(--color-fg-2)" fontSize={12}>{tr(c.label)}</text>
                {t.map((v) => { const y = Math.round(c.y + c.h - (v / top) * c.h) + 0.5; return <g key={v}><line x1={left} x2={width} y1={y} y2={y} stroke="var(--color-line)" /><text x={left - 8} y={y + 3.5} textAnchor="end" fill="var(--color-fg-3)" fontSize={10.5}>{num(v)}</text></g>; })}
                <line x1={left} x2={width} y1={c.y + c.h + 0.5} y2={c.y + c.h + 0.5} stroke="var(--color-line-strong)" />
                {s.points.map((x, i) => {
                  const h = (x[c.key] / top) * c.h, r = Math.min(4, bar / 3, h);
                  return h > 0 && <path key={x.start} d={`M${left + i * col + (col - bar) / 2} ${c.y + c.h} v${-(h - r)} q0 ${-r} ${r} ${-r} h${bar - 2 * r} q${r} 0 ${r} ${r} v${h - r} z`} fill={c.color} opacity={isPartial(s, i, period) ? 0.5 : 1} />;
                })}
              </g>
            );
          })}
          {s.points.map((x, i) => i % every === 0 && left + i * col + 40 < width + 12 && <text key={x.start} x={left + i * col + (col - bar) / 2} y={bottom + 17} fill="var(--color-fg-3)" fontSize={10.5}>{bucketLabel(tr, s, i)}</text>)}
        </svg>)}
      <div aria-live="polite" className="sr-only">{p && tr('{0}: {1} discovered, {2} won, {3}', bucketLabel(tr, s, on!, true), p.discovered, p.won, tr.money(p.revenue, currency))}</div>
      {p && (<Tip x={left + on! * col + col / 2 + (left + on! * col > width / 2 ? -188 : 12)} width={width} y={30}>
          <p className="mb-1 text-fg-3">{bucketLabel(tr, s, on!, true)}{isPartial(s, on!, period) && tr(', part of it')}</p>
          {[[INK.leads, num(p.discovered), 'discovered'], [INK.won, num(p.won), 'won'], [INK.won, tr.money(p.revenue, currency), 'revenue']].map(([c, v, l], i) => <p key={l} className="tnum flex items-center gap-2"><span className="h-0.5 w-3" style={{ background: i === 2 ? 'transparent' : c }} /><span className="text-sm font-medium text-fg">{tr(v)}</span>{tr(l)}</p>)}
        </Tip>)}
    </div>
  );
}
