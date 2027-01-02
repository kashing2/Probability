'use client';
import { ArrowDown, ArrowUp } from 'lucide-react';
import Link from 'next/link';
import { useRef, useState, type ReactNode } from 'react';
import { SERVICE_LABEL } from '@/lib/catalogue';
import { industryById, type ServiceId } from '@/lib/taxonomy';
import type { Business, Member } from '@/lib/types';
import { SampleBadge, Score, SiteBadge, StageBadge } from '../lead';
import { cx } from '../ui';
import { sourceLabel } from './labels';
import { AssigneePicker, InlineText, Tag, TagCell } from './pickers';
import { StagePicker } from './stage-select';
import type { StageId } from '@/lib/stages';
import { useTr, type RichTr } from '../i18n';

export type SortKey = 'score' | 'recent' | 'name' | 'stage' | 'updated' | 'value' | 'follow_up' | 'contact';
/** Direction a column starts with. Must match the natural order in listBusinesses. */
const NATURAL: Record<SortKey, 'asc' | 'desc'> = { score: 'desc', recent: 'desc', name: 'asc', stage: 'asc', updated: 'desc', value: 'desc', follow_up: 'asc', contact: 'desc' };

export interface RowActions {
  write: boolean;
  members: Member[];
  /** Saves a change. Resolves to false when the server refused it. */
  patch: (b: Business, body: object) => Promise<boolean>;
  stage: (b: Business, to: StageId) => void;
}
interface Column { id: string; label: string; width: number; sort?: SortKey; right?: boolean; cell: (b: Business, a: RowActions, tr: RichTr) => ReactNode }
const none = <span className="text-fg-3" aria-hidden>–</span>;

export const COLUMNS: Column[] = [
  { id: 'stage', label: 'Stage', width: 156, sort: 'stage', cell: (b, a, tr) => (a.write ? <StagePicker stage={b.stage} label={tr('Stage of {0}', b.name)} onPick={(to) => a.stage(b, to)} /> : <StageBadge stage={b.stage} />) },
  { id: 'score', label: 'Score', width: 108, sort: 'score', cell: (b) => <Score value={b.opportunity_score} confidence={b.score_confidence} /> },
  { id: 'industry', label: 'Industry', width: 150, cell: (b, _a, tr) => (b.industry ? <span className="truncate text-fg-2">{tr(industryById.get(b.industry)?.label.en ?? b.industry)}</span> : none) },
  { id: 'place', label: 'Location', width: 168, cell: (b, _a, tr) => <span className="truncate text-fg-2">{tr.place(b)}</span> },
  { id: 'website_status', label: 'Website check', width: 174, cell: (b) => <SiteBadge status={b.website_status} listed={!!b.website_url} /> },
  { id: 'website', label: 'Website', width: 190, cell: (b, a, tr) => <InlineText value={b.website_url} display={b.website_domain} disabled={!a.write} label={tr('Website of {0}', b.name)} placeholder={tr('Add website')} href={b.website_url ?? undefined} onSave={(v) => a.patch(b, { website_url: v })} /> },
  { id: 'phone', label: 'Phone', width: 156, cell: (b, a, tr) => <InlineText value={b.phone} disabled={!a.write} label={tr('Phone of {0}', b.name)} placeholder={tr('Add phone')} onSave={(v) => a.patch(b, { phone: v })} /> },
  { id: 'email', label: 'Email', width: 190, cell: (b, a, tr) => <InlineText value={b.email} disabled={!a.write} label={tr('Email of {0}', b.name)} placeholder={tr('Add email')} onSave={(v) => a.patch(b, { email: v })} /> },
  { id: 'assignee', label: 'Assigned to', width: 132, cell: (b, a, tr) => <AssigneePicker value={b.assigned_to} members={a.members} disabled={!a.write} label={tr('Assign {0}', b.name)} onPick={(id) => void a.patch(b, { assigned_to: id })} /> },
  { id: 'tags', label: 'Tags', width: 176, cell: (b, a, tr) => <TagCell value={b.tags} disabled={!a.write} label={tr('Tags of {0}', b.name)} onSave={(tags) => void a.patch(b, { tags })} /> },
  { id: 'value', label: 'Open deals', width: 104, sort: 'value', right: true, cell: (b, _a, tr) => (b.open_value ? <span className="tnum">{tr.money(b.open_value)}</span> : none) },
  { id: 'follow_up', label: 'Next follow-up', width: 128, sort: 'follow_up', cell: (b, _a, tr) => (b.next_follow_up ? <span title={tr.date(b.next_follow_up)} className={cx('tnum', new Date(b.next_follow_up) < new Date() ? 'text-bad' : 'text-fg-2')}>{tr.relativeDay(b.next_follow_up)}</span> : none) },
  { id: 'contact', label: 'Last contact', width: 112, sort: 'contact', cell: (b, _a, tr) => (b.last_contact_at ? <span title={tr.date(b.last_contact_at)} className="tnum text-fg-2">{tr.ago(b.last_contact_at)}</span> : none) },
  { id: 'services', label: 'Could offer', width: 190, cell: (b, _a, tr) => (b.recommended_services.length ? <span className="truncate text-fg-2">{tr.list(b.recommended_services.map((s) => SERVICE_LABEL[s as ServiceId]?.en ?? s))}</span> : none) },
  { id: 'source', label: 'Source', width: 132, cell: (b, _a, tr) => <span className="truncate text-fg-2">{tr(sourceLabel(b.acquisition_source))}</span> },
  { id: 'recent', label: 'Added', width: 104, sort: 'recent', cell: (b, _a, tr) => <span className="tnum text-fg-2">{tr.date(b.discovered_at)}</span> },
  { id: 'updated', label: 'Changed', width: 104, sort: 'updated', cell: (b, _a, tr) => <span className="tnum text-fg-2">{tr.ago(b.updated_at)}</span> }
];
export const DEFAULT_COLUMNS = ['stage', 'score', 'industry', 'place', 'website', 'website_status', 'phone', 'assignee', 'tags', 'value', 'follow_up'];

export function LeadsTable({ items, columns, sort, dir, onSort, selected, onSelect, actions, loading }: {
  items: Business[]; columns: string[]; sort: SortKey; dir?: 'asc' | 'desc'; onSort: (s: SortKey, d?: 'asc' | 'desc') => void; selected: Set<string>; onSelect: (s: Set<string>) => void; actions: RowActions; loading?: boolean;
}) {
  const tr = useTr();
  const cols = COLUMNS.filter((c) => columns.includes(c.id));
  const last = useRef<string | null>(null);
  const [scrolled, setScrolled] = useState(false);
  const all = items.length > 0 && items.every((b) => selected.has(b.id));
  const some = !all && items.some((b) => selected.has(b.id));
  const direction = dir ?? NATURAL[sort];
  const toggle = (id: string, shift: boolean) => {
    const next = new Set(selected);
    const on = !next.has(id);
    const [a, b] = [items.findIndex((x) => x.id === last.current), items.findIndex((x) => x.id === id)];
    const range = shift && a >= 0 ? items.slice(Math.min(a, b), Math.max(a, b) + 1).map((x) => x.id) : [id];
    for (const x of range) if (on) next.add(x); else next.delete(x);
    last.current = id;
    onSelect(next);
  };
  const clickSort = (s: SortKey) => {
    const d = s === sort ? (direction === 'asc' ? 'desc' : 'asc') : NATURAL[s];
    onSort(s, d === NATURAL[s] ? undefined : d);
  };
  const head = 'sticky top-0 border-b border-line bg-coal px-3 text-left text-xs font-medium text-fg-3';
  const edge = scrolled && 'shadow-[inset_-1px_0_0_var(--color-line-strong)]';
  const header = (label: string, s?: SortKey, right?: boolean) => s ? (<button type="button" onClick={() => clickSort(s)} className={cx('-mx-1 inline-flex h-7 max-w-full items-center gap-1 rounded px-1 hover:text-fg', right && 'justify-end', s === sort && 'text-fg')}>
      <span className="truncate">{tr(label)}</span>{s === sort && (direction === 'asc' ? <ArrowUp className="size-3" aria-hidden /> : <ArrowDown className="size-3" aria-hidden />)}
    </button>) : <span className="truncate">{tr(label)}</span>;
  const aria = (s?: SortKey) => (s && s === sort ? (direction === 'asc' ? 'ascending' : 'descending') : undefined);
  return (
    <div className="min-h-0 flex-1 overflow-auto overscroll-x-contain" onScroll={(e) => setScrolled(e.currentTarget.scrollLeft > 4)} aria-busy={loading}>
      <table className={cx('border-separate border-spacing-0 text-xs transition-opacity', loading && 'opacity-60')} style={{ tableLayout: 'fixed', width: `max(100%, ${36 + 256 + cols.reduce((n, c) => n + c.width, 0)}px)` }}>
        <colgroup><col style={{ width: 36 }} /><col style={{ width: 256 }} />{cols.map((c) => <col key={c.id} style={{ width: c.width }} />)}<col /></colgroup>
        <thead>
          <tr className="h-8.5">
            <th scope="col" className={cx(head, 'left-0 z-20 pr-0')}>{actions.write && <input type="checkbox" aria-label={tr('Select this page')} checked={all} ref={(e) => { if (e) e.indeterminate = some; }} onChange={() => onSelect(all ? new Set([...selected].filter((id) => !items.some((b) => b.id === id))) : new Set([...selected, ...items.map((b) => b.id)]))} className="block size-3.5 accent-violet" />}</th>
            <th scope="col" aria-sort={aria('name')} className={cx(head, 'left-9 z-20', edge)}>{header('Business', 'name')}</th>
            {cols.map((c) => <th key={c.id} scope="col" aria-sort={aria(c.sort)} className={cx(head, 'z-10', c.right && 'text-right')}>{header(c.label, c.sort, c.right)}</th>)}
            <th className={cx(head, 'z-10')} aria-hidden />
          </tr>
        </thead>
        <tbody>
          {items.map((b) => {
            const on = selected.has(b.id);
            const bg = on ? 'bg-[#1b1526] group-hover:bg-[#20182e]' : 'bg-graphite group-hover:bg-[#17171b]';
            const td = cx('h-9 border-b border-line px-3 transition-colors', bg);
            return (
              <tr key={b.id} className="group" aria-selected={on}>
                <td className={cx(td, 'sticky left-0 z-[5] pr-0')}>{actions.write && <input type="checkbox" aria-label={tr('Select {0}', b.name)} checked={on} onChange={(e) => toggle(b.id, (e.nativeEvent as MouseEvent).shiftKey)} className={cx('block size-3.5 accent-violet transition-opacity', !on && !selected.size && 'opacity-45 group-hover:opacity-100 focus-visible:opacity-100')} />}</td>
                <th scope="row" className={cx(td, 'sticky left-9 z-[5] text-left font-normal', edge)}>
                  <span className="flex min-w-0 items-center gap-2"><Link href={`/leads/${b.id}`} title={b.name} className="truncate rounded-sm text-sm font-medium text-fg hover:underline hover:decoration-fg-3 hover:underline-offset-3">{b.name}</Link>{b.is_sample && <SampleBadge />}</span>
                </th>
                {cols.map((c) => <td key={c.id} className={cx(td, 'max-w-0', c.right && 'text-right')}><span className={cx('flex min-w-0 items-center', c.right && 'justify-end')}>{c.cell(b, actions, tr)}</span></td>)}
                <td className={td} />
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}

/** Phones get one line per lead with the facts that decide whether to open it. */
export function LeadsList({ items, actions, loading, selected, onSelect }: { items: Business[]; actions: RowActions; loading?: boolean; selected?: Set<string>; onSelect?: (s: Set<string>) => void }) {
  const tr = useTr();
  const toggle = (id: string) => { const next = new Set(selected); if (!next.delete(id)) next.add(id); onSelect?.(next); };
  return (
    <ul className={cx('divide-y divide-line transition-opacity', loading && 'opacity-60')}>
      {items.map((b) => (
        <li key={b.id} className={cx('px-3.5 py-3', selected?.has(b.id) && 'bg-[#1b1526]')}>
          <div className="flex items-start gap-3">
            {selected && <label className="-my-3 -ml-3.5 flex size-11 shrink-0 cursor-pointer items-center justify-center"><input type="checkbox" aria-label={tr('Select {0}', b.name)} checked={selected.has(b.id)} onChange={() => toggle(b.id)} className="size-4.5 accent-violet" /></label>}
            <Link href={`/leads/${b.id}`} className="min-w-0 flex-1"><span className="block break-words text-base font-medium leading-5">{b.name}</span><span className="mt-0.5 block truncate text-xs text-fg-3">{[b.industry && tr(industryById.get(b.industry)?.label.en), tr.place(b)].filter(Boolean).join(tr(', '))}</span></Link>
            <Score value={b.opportunity_score} confidence={b.score_confidence} />
          </div>
          <div className="mt-2 flex flex-wrap items-center gap-x-2 gap-y-1.5">
            {actions.write ? <StagePicker className="[&>span]:h-7" stage={b.stage} label={tr('Stage of {0}', b.name)} onPick={(to) => actions.stage(b, to)} /> : <StageBadge stage={b.stage} />}
            {b.is_sample && <SampleBadge />}
            {b.next_follow_up && <span className={cx('tnum text-xs', new Date(b.next_follow_up) < new Date() ? 'text-bad' : 'text-fg-3')}>{tr.relativeDay(b.next_follow_up)}</span>}
            {!!b.open_value && <span className="tnum text-xs text-fg-2">{tr.money(b.open_value)}</span>}
            {b.tags.slice(0, 2).map((t) => <Tag key={t}>{t}</Tag>)}
          </div>
        </li>
      ))}
    </ul>
  );
}
