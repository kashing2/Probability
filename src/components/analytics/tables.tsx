'use client';
import { ArrowDown, ArrowUp } from 'lucide-react';
import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import type { Performance } from '@/lib/analytics';
import { num, percent } from '@/lib/format';
import { cx } from '../ui';
import { INK } from './parts';
import { useTr } from '../i18n';

const COLUMNS = [
  { id: 'leads', label: 'Leads' }, { id: 'contacted', label: 'Contacted' }, { id: 'won', label: 'Won' }, { id: 'revenue', label: 'Revenue' }
] as const;

/** Leads, contact and results per group. The bar behind the first number gives the size at a glance; everything else is plain figures. */
export function PerformanceTable({ rows, name, what, href, currency }: { rows: Performance[]; name: (id: string) => string; what: string; href: (id: string) => string; currency: string }) {
  const tr = useTr();
  const [sort, setSort] = useState<{ by: (typeof COLUMNS)[number]['id']; down: boolean }>({ by: 'leads', down: true });
  const [all, setAll] = useState(false);
  const sorted = [...rows].sort((a, b) => (sort.down ? b[sort.by] - a[sort.by] : a[sort.by] - b[sort.by]) || b.leads - a.leads || name(a.id).localeCompare(name(b.id)));
  const max = Math.max(1, ...rows.map((r) => r.leads));
  const shown = all ? sorted : sorted.slice(0, 8);
  return (
    <>
      <table className="w-full table-fixed text-sm">
        <thead><tr className="text-xs text-fg-3">
          <th scope="col" className="w-[38%] pb-2 text-left font-medium max-md:w-[34%]">{tr(what)}</th>
          {COLUMNS.map((c) => (
            <th key={c.id} scope="col" aria-sort={sort.by === c.id ? (sort.down ? 'descending' : 'ascending') : 'none'} className="pb-2 text-right font-medium">
              <button type="button" onClick={() => setSort({ by: c.id, down: sort.by === c.id ? !sort.down : true })} className={cx('inline-flex items-center gap-1 hover:text-fg max-md:-my-2 max-md:py-2', sort.by === c.id && 'text-fg')}>{sort.by === c.id && (sort.down ? <ArrowDown className="size-3" /> : <ArrowUp className="size-3" />)}{tr(c.label)}</button>
            </th>
          ))}
        </tr></thead>
        <tbody>
          {shown.map((r) => (
            <tr key={r.id} className="border-t border-line hover:bg-slate">
              <th scope="row" className="py-1.5 pr-3 text-left font-normal">
                <span className="block truncate leading-5">{r.id ? <Link href={href(r.id)} className="hover:underline">{tr(name(r.id))}</Link> : <span className="text-fg-3">{tr(name(''))}</span>}</span>
                <span className="mt-0.5 block h-[3px]"><span className="block h-full rounded-r-sm" style={{ width: `${(r.leads / max) * 100}%`, background: INK.leads }} /></span>
              </th>
              <td className="tnum text-right">{num(r.leads)}</td>
              <td className="tnum text-right">{num(r.contacted)}<span className="ml-1.5 inline-block w-8 text-xs text-fg-3 max-md:hidden">{percent(r.contacted, r.leads)}</span></td>
              <td className={cx('tnum text-right', !r.won && 'text-fg-3')}>{num(r.won)}</td>
              <td className={cx('tnum text-right', !r.revenue && 'text-fg-3')}>{tr.money(r.revenue, currency)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {rows.length > 8 && <button type="button" onClick={() => setAll(!all)} className="mt-2 text-xs text-fg-2 underline-offset-2 hover:text-fg hover:underline max-md:py-2">{all ? tr('Show the first 8') : tr('Show all {0}', rows.length)}</button>}
    </>
  );
}

export const PlainTable = ({ head, rows, label }: { head: string[]; rows: ReactNode[][]; label: string }) => {
  const tr = useTr();
  return (
  <div className="max-h-72 overflow-auto" tabIndex={0} role="region" aria-label={tr(label)}>
    <table className="w-full text-sm">
      <thead className="sticky top-0 bg-graphite"><tr className="text-xs text-fg-3">{head.map((h, i) => <th key={h} scope="col" className={cx('pb-2 font-medium', i ? 'pl-3 text-right' : 'text-left')}>{tr(h)}</th>)}</tr></thead>
      <tbody>{rows.map((r, k) => <tr key={k} className="border-t border-line">{r.map((c, i) => (i ? <td key={i} className="tnum py-1.5 pl-3 text-right">{c}</td> : <th key={i} scope="row" className="py-1.5 text-left font-normal text-fg-2">{c}</th>))}</tr>)}</tbody>
    </table>
  </div>
);
};
