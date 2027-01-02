'use client';
import {
  closestCenter, DndContext, DragOverlay, KeyboardSensor, MouseSensor, TouchSensor, useDraggable, useDroppable, useSensor, useSensors,
  type Announcements, type CollisionDetection, type DragEndEvent, type DragMoveEvent, type KeyboardCoordinateGetter
} from '@dnd-kit/core';
import { ChevronLeft, ChevronRight, ChevronsLeftRight, ChevronsRightLeft, GripVertical } from 'lucide-react';
import Link from 'next/link';
import { memo, useMemo, useRef, useState } from 'react';
import { api, errorText, qs, useApi } from '@/lib/client';
import { num } from '@/lib/format';
import { stageById, STAGES, type StageId } from '@/lib/stages';
import type { Member } from '@/lib/types';
import type { PipelineCard, PipelineColumn } from '@/server/crm/pipeline';
import { SampleBadge, Score } from '../lead';
import { useViewer } from '../shell';
import { Button, buttonClass, cx, Empty, ErrorNote, IconButton, PageHeader, Select, Skeleton, useToast } from '../ui';
import { FilterBar, SearchBox, useUrlFilters } from './filters';
import { useMembers, usePreference, useWide } from './hooks';
import { Avatar, Tag } from './pickers';
import { StagePicker, useStageMove } from './stage-select';
import { useTr } from '../i18n';

type Board = { columns: PipelineColumn[] };
interface Target { stage: StageId; index: number }
const COLLAPSIBLE: StageId[] = ['won', 'lost', 'later', 'dnc'];
const CLOSED: StageId[] = ['won', 'lost', 'dnc'];
const EXTRA = ['sort', 'show'] as const;
const WITHOUT = ['stage'] as 'stage'[];

/** Place for a card between two neighbours. Cards without a neighbour go one step beyond the end. */
export function positionAt(items: { id: string; board_position: number }[], index: number, moving: string) {
  const rest = items.filter((c) => c.id !== moving);
  const [before, after] = [rest[index - 1]?.board_position, rest[index]?.board_position];
  return before !== undefined && after !== undefined ? (before + after) / 2 : after !== undefined ? after - 1 : before !== undefined ? before + 1 : 0;
}
function withMove(d: Board, card: PipelineCard, to: Target): Board {
  return {
    columns: d.columns.map((c) => {
      const leaving = c.stage === card.stage;
      const arriving = c.stage === to.stage;
      if (!leaving && !arriving) return c;
      const items = c.items.filter((x) => x.id !== card.id);
      if (arriving) items.splice(to.index, 0, { ...card, stage: to.stage });
      const worth = card.open_value;
      const sample = card.is_sample ? Number(arriving) - Number(leaving) : 0;
      return { ...c, items, samples: c.samples + sample, sample_value: c.sample_value + (c.stage !== 'won' ? sample * worth : 0), count: c.count + Number(arriving) - Number(leaving), value: c.value + (arriving && !leaving && c.stage !== 'won' ? worth : 0) - (leaving && !arriving && c.stage !== 'won' ? worth : 0) };
    })
  };
}

export function PipelineView() {
  const tr = useTr();
  const { can } = useViewer();
  const wide = useWide();
  const [params, setParams] = useUrlFilters(EXTRA);
  const { sort = 'manual', show = '', ...filters } = params;
  const key = `/api/pipeline${qs({ ...filters, sort })}`;
  const { data, error, mutate } = useApi<Board>(key);
  const members = useMembers();
  const toast = useToast();
  const { move, dialog } = useStageMove((saved) => { if (!saved) void mutate(); });
  const [loading, setLoading] = useState<StageId | null>(null);
  const write = can('leads.write');
  const columns = data?.columns ?? [];
  const active = columns.filter((c) => !CLOSED.includes(c.stage));
  const total = columns.reduce((s, c) => s + c.count, 0);
  const samples = active.reduce((s, c) => s + c.samples, 0);

  const go = (card: PipelineCard, to: Target) => {
    const target = columns.find((c) => c.stage === to.stage);
    if (!target) return;
    const manual = sort === 'manual';
    if (card.stage === to.stage && !manual) return;
    if (card.stage === to.stage && target.items.findIndex((c) => c.id === card.id) === to.index) return;
    const position = manual ? positionAt(target.items, to.index, card.id) : undefined;
    // Shown at once. A refusal or a cancelled dialog loads the real state again.
    void mutate((d) => d && withMove(d, { ...card, board_position: position ?? card.board_position }, to), { revalidate: false });
    move(card, to.stage, position);
  };
  const more = async (stage: StageId) => {
    setLoading(stage);
    try {
      const have = columns.find((c) => c.stage === stage)!.items;
      const r = await api<Board>(`/api/pipeline${qs({ ...filters, sort, stage, offset: have.length })}`);
      const known = new Set(have.map((c) => c.id));
      void mutate((d) => d && { columns: d.columns.map((c) => (c.stage === stage ? { ...c, items: [...c.items, ...r.columns[0]!.items.filter((x) => !known.has(x.id))] } : c)) }, { revalidate: false });
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setLoading(null);
  };
  const shared = { members, write, onMore: more, loading };
  return (
    <div>
      <PageHeader title={tr('Sales Pipeline')} description={data ? tr(samples ? '{0} active leads, {1} in open deals. {2} sample leads are not counted here.' : '{0} active leads, {1} in open deals', num(active.reduce((s, c) => s + c.count - c.samples, 0)), tr.money(active.reduce((s, c) => s + c.value - c.sample_value, 0)), num(samples)) : tr('Loading your pipeline')} />
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <SearchBox className="w-64 max-md:w-full" placeholder={tr('Search leads')} value={filters.q ?? ''} onChange={(q) => setParams({ ...params, q })} />
        <FilterBar filters={filters} onChange={(f) => setParams({ ...f, sort: params.sort ?? '', show })} without={WITHOUT} />
        <span className="w-44 max-md:min-w-0 max-md:flex-1 md:ml-auto"><Select aria-label={tr('Order cards by')} value={sort} onChange={(e) => setParams({ ...params, sort: e.target.value === 'manual' ? '' : e.target.value })}><option value="manual">{tr('My own order')}</option><option value="score">{tr('Highest score')}</option><option value="value">{tr('Highest value')}</option><option value="recent">{tr('Moved most recently')}</option></Select></span>
      </div>
      {error && <div className="mb-3"><ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote></div>}
      {!data ? !error && <div className="flex gap-2.5 overflow-hidden">{Array.from({ length: 5 }, (_, i) => <Skeleton key={i} className="h-80 w-66 shrink-0" />)}</div>
        : !total && !Object.values(filters).some(Boolean) ? <div className="panel"><Empty title={tr('No leads in the pipeline yet')} action={<Link href="/leads?add=1" className={buttonClass('primary')}>{tr('Add leads')}</Link>}>{tr('Every lead you save appears here, starting in Discovered.')}</Empty></div>
          : wide ? <Columns {...shared} columns={columns} onMove={go} /> : <OneStage {...shared} columns={columns} stage={(show as StageId) || firstBusy(columns)} onStage={(s) => setParams({ ...params, show: s })} onMove={go} />}
      {dialog}
    </div>
  );
}
const firstBusy = (c: PipelineColumn[]) => c.find((x) => x.count)?.stage ?? 'discovered';

/* ---------- desktop ---------- */

interface Shared { columns: PipelineColumn[]; members: Member[]; write: boolean; loading: StageId | null; onMore: (s: StageId) => void; onMove: (c: PipelineCard, to: Target) => void }

/** The column under the card's centre. Height is ignored, so a card dropped below a short column still lands in it. */
const byColumn: CollisionDetection = (args) => {
  const x = args.pointerCoordinates?.x ?? args.collisionRect.left + args.collisionRect.width / 2;
  const hit = args.droppableContainers.find((c) => { const r = args.droppableRects.get(c.id); return !!r && x >= r.left - 5 && x <= r.right + 5; });
  return hit ? [{ id: hit.id }] : closestCenter(args);
};
const cardsIn = (stage: string, skip: string) => [...document.querySelectorAll<HTMLElement>(`[data-stage="${stage}"] [data-card]`)].filter((e) => e.dataset.card !== skip);

/** Arrow keys: left and right change column, up and down pass one card. */
const byArrow: KeyboardCoordinateGetter = (event, { context: { active, droppableRects, collisionRect } }) => {
  if (!['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(event.code) || !active || !collisionRect) return;
  event.preventDefault();
  const cols = [...droppableRects].map(([id, r]) => ({ id: String(id), r })).sort((a, b) => a.r.left - b.r.left);
  const middle = collisionRect.left + collisionRect.width / 2;
  const at = Math.max(0, cols.findIndex((c) => middle >= c.r.left - 5 && middle <= c.r.right + 5));
  if (event.code === 'ArrowLeft' || event.code === 'ArrowRight') {
    const next = cols[at + (event.code === 'ArrowRight' ? 1 : -1)];
    return next && { x: next.r.left + next.r.width / 2 - collisionRect.width / 2, y: next.r.top + 48 };
  }
  const y = collisionRect.top + collisionRect.height / 2;
  const mids = cardsIn(cols[at]!.id, String(active.id)).map((e) => { const r = e.getBoundingClientRect(); return r.top + r.height / 2; });
  const mid = event.code === 'ArrowDown' ? mids.find((m) => m > y) : mids.findLast((m) => m < y);
  return mid === undefined ? undefined : { x: collisionRect.left, y: mid + (event.code === 'ArrowDown' ? 2 : -2) - collisionRect.height / 2 };
};

function Columns({ columns, members, write, loading, onMore, onMove }: Shared) {
  const tr = useTr();
  const [collapsed, setCollapsed] = usePreference<StageId[]>('scout.board.collapsed', ['lost', 'later', 'dnc']);
  const [drag, setDrag] = useState<PipelineCard | null>(null);
  const [target, setTarget] = useState<Target | null>(null);
  // A small distance keeps clicks on links working. A short press keeps touch scrolling working.
  const sensors = useSensors(useSensor(MouseSensor, { activationConstraint: { distance: 5 } }), useSensor(TouchSensor, { activationConstraint: { delay: 180, tolerance: 8 } }), useSensor(KeyboardSensor, { coordinateGetter: byArrow }));
  const find = (id: unknown) => columns.flatMap((c) => c.items).find((c) => c.id === id) ?? null;
  const locate = (e: DragMoveEvent | DragEndEvent): Target | null => {
    const r = e.active.rect.current.translated;
    if (!e.over || !r) return null;
    const stage = e.over.id as StageId;
    const y = r.top + r.height / 2;
    const mids = cardsIn(stage, String(e.active.id)).map((el) => { const b = el.getBoundingClientRect(); return b.top + b.height / 2; });
    return { stage, index: mids.filter((m) => m < y).length };
  };
  const latest = useRef<Target | null>(null);
  const track = (e: DragMoveEvent) => {
    const t = locate(e);
    latest.current = t;
    setTarget((p) => (p?.stage === t?.stage && p?.index === t?.index ? p : t));
  };
  const end = () => { setDrag(null); setTarget(null); };
  const say = (id: unknown) => (id ? stageById[id as StageId]?.label : undefined);
  const announcements: Announcements = {
    onDragStart: ({ active }) => tr('Picked up {0}.', find(active.id)?.name),
    onDragOver: ({ over }) => (over ? `Over ${say(over.id)}.` : undefined),
    onDragEnd: ({ active, over }) => (over ? `Dropped ${find(active.id)?.name} in ${say(over.id)}.` : 'Dropped.'),
    onDragCancel: ({ active }) => tr('Cancelled. {0} stays where it was.', find(active.id)?.name)
  };
  return (
    <DndContext sensors={sensors} collisionDetection={byColumn} onDragStart={(e) => setDrag(find(e.active.id))} onDragMove={track} onDragCancel={end}
      onDragEnd={(e) => { const card = find(e.active.id); const t = locate(e) ?? latest.current; end(); if (card && t && e.over) onMove(card, t); }}
      accessibility={{ announcements, screenReaderInstructions: { draggable: tr('Press Space to pick up the card, arrow keys to move it between stages, Space to drop it and Escape to cancel.') } }}>
      <div className="relative -mx-7 flex gap-2 overflow-x-auto px-7 pb-3" style={{ height: 'calc(100dvh - 11rem)' }}>
        {columns.map((c) => (
          <Column key={c.stage} column={c} members={members} write={write} dragging={drag?.id ?? null} line={target?.stage === c.stage && drag ? target.index : null} loading={loading === c.stage} onMore={onMore}
            collapsed={COLLAPSIBLE.includes(c.stage) && collapsed.includes(c.stage)} onCollapse={COLLAPSIBLE.includes(c.stage) ? () => setCollapsed(collapsed.includes(c.stage) ? collapsed.filter((s) => s !== c.stage) : [...collapsed, c.stage]) : undefined} />
        ))}
      </div>
      <DragOverlay dropAnimation={null}>{drag && <div className="w-[15.5rem] rotate-[1.2deg] cursor-grabbing"><CardBody card={drag} members={members} lifted /></div>}</DragOverlay>
    </DndContext>
  );
}

const Column = memo(function Column({ column: c, members, write, collapsed, onCollapse, dragging, line, loading, onMore }: { column: PipelineColumn; members: Member[]; write: boolean; collapsed: boolean; onCollapse?: () => void; dragging: string | null; line: number | null; loading: boolean; onMore: (s: StageId) => void }) {
  const tr = useTr();
  const { setNodeRef } = useDroppable({ id: c.stage, disabled: !write });
  const s = stageById[c.stage];
  const over = line !== null;
  if (collapsed)
    return (
      <section ref={setNodeRef} data-stage={c.stage} aria-label={tr(s.label)} className={cx('flex w-10 shrink-0 flex-col items-center rounded-lg border transition-colors', over ? 'border-violet-hi bg-violet-tint' : 'border-line bg-coal')}>
        <button type="button" onClick={onCollapse} aria-expanded={false} className="flex h-full w-full flex-col items-center gap-3 rounded-lg py-3 text-fg-3 hover:text-fg">
          <ChevronsLeftRight className="size-3.5" aria-hidden /><span className="tnum text-xs">{num(c.count)}</span>
          <span className="flex items-center gap-2 text-xs font-medium [writing-mode:vertical-rl]"><span className="size-1.5 rounded-full" style={{ background: s.color }} aria-hidden />{tr(s.label)}</span><span className="sr-only">{tr('Open this column')}</span>
        </button>
      </section>
    );
  const rest = c.items.filter((x) => x.id !== dragging);
  // The line is drawn before this card. It counts without the card being moved, as the drop does.
  const before = line === null ? null : (rest[line]?.id ?? 'end');
  const still = line !== null && c.items[line]?.id === dragging;
  return (
    <section ref={setNodeRef} data-stage={c.stage} aria-label={tr('{0}, {1} leads', tr(s.label), c.count)} className={cx('flex w-66 shrink-0 flex-col rounded-lg border bg-coal transition-colors', over ? 'border-line-strong bg-[#0f0f13]' : 'border-line')}>
      <header className="flex h-11 shrink-0 items-center gap-2 px-3">
        <span className="size-2 shrink-0 rounded-full" style={{ background: s.color }} aria-hidden />
        <h2 className="min-w-0 truncate text-sm">{tr(s.label)}</h2>
        <span className="tnum text-xs text-fg-3">{num(c.count)}</span>
        <span className="tnum ml-auto text-xs text-fg-2">{c.value ? tr.money(c.value) : ''}</span>
        {onCollapse && <IconButton label={tr('Collapse {0}', tr(s.label))} onClick={onCollapse} className="-mr-1.5 size-6 [&_svg]:size-3.5"><ChevronsRightLeft /></IconButton>}
      </header>
      <ul className="min-h-0 flex-1 overflow-y-auto px-1.5 pb-2">
        {c.items.map((card) => <Card key={card.id} card={card} members={members} write={write} line={before === card.id && !still} />)}
        <li aria-hidden className={cx('mx-1 h-0.5 rounded-full', before === 'end' && !still ? 'bg-violet-hi' : 'bg-transparent')} />
        {!c.items.length && !over && <li className="px-2 py-6 text-center text-xs text-fg-3">{tr('No leads')}</li>}
        {c.items.length < c.count && <li className="p-1.5"><Button size="sm" variant="ghost" className="w-full" busy={loading} onClick={() => onMore(c.stage)}>{tr('Show {0} more of {1}', num(Math.min(100, c.count - c.items.length)), num(c.count))}</Button></li>}
      </ul>
    </section>
  );
});

const Card = memo(function Card({ card, members, write, line }: { card: PipelineCard; members: Member[]; write: boolean; line: boolean }) {
  const tr = useTr();
  const { setNodeRef, setActivatorNodeRef, listeners, attributes, isDragging } = useDraggable({ id: card.id, disabled: !write, attributes: { roleDescription: tr('draggable') } });
  const { onKeyDown, ...pointer } = (listeners ?? {}) as Record<string, (e: unknown) => void>;
  return (
    <li ref={setNodeRef} data-card={card.id} {...pointer} className={cx('relative pb-1.5 before:absolute before:inset-x-1 before:-top-1 before:h-0.5 before:rounded-full', line ? 'before:bg-violet-hi' : 'before:bg-transparent', isDragging && 'opacity-30')}>
      <CardBody card={card} members={members} handle={write && <button ref={setActivatorNodeRef} type="button" {...attributes} aria-label={tr('Move {0}', card.name)} onKeyDown={onKeyDown} className="-mr-1 -mt-0.5 flex size-6 shrink-0 cursor-grab items-center justify-center rounded text-fg-3 opacity-0 transition-opacity focus-visible:opacity-100 group-hover:opacity-100"><GripVertical className="size-3.5" /></button>} />
    </li>
  );
});

function CardBody({ card: c, members, handle, lifted, children }: { card: PipelineCard; members: Member[]; handle?: React.ReactNode; lifted?: boolean; children?: React.ReactNode }) {
  const tr = useTr();
  const late = c.next_follow_up && new Date(c.next_follow_up) < new Date();
  const value = c.stage === 'won' ? c.won_value : c.open_value;
  return (
    <div className={cx('group rounded-md border bg-graphite p-2.5 transition-[border-color,background-color]', lifted ? 'border-violet-hi shadow-2xl shadow-black' : 'border-line hover:border-line-strong hover:bg-[#16161a]')}>
      <div className="flex items-start gap-1.5">
        <Link href={`/leads/${c.id}`} draggable={false} className="min-w-0 flex-1 break-words text-sm font-medium leading-[1.15rem] hover:underline hover:decoration-fg-3 hover:underline-offset-3">{c.name}</Link>
        {handle}
      </div>
      <p className="mt-0.5 truncate text-xs text-fg-3">{tr.place(c)}</p>
      <div className="mt-2 flex items-center justify-between gap-2"><span className={cx(c.opportunity_score !== null && '-ml-1.5')}><Score value={c.opportunity_score} confidence={c.score_confidence} /></span>{value > 0 && <span className="tnum text-xs font-medium">{tr.money(value)}</span>}</div>
      {(c.next_follow_up || c.tags.length > 0 || c.assigned_to || c.is_sample || c.lost_reason) && (<div className="mt-2 flex min-w-0 items-center gap-1.5">
          <span className="flex min-w-0 flex-1 flex-wrap items-center gap-1.5">
            {c.next_follow_up && <span title={tr('Next follow-up {0}', tr.date(c.next_follow_up))} className={cx('tnum text-2xs', late ? 'text-bad' : 'text-fg-2')}>{tr.relativeDay(c.next_follow_up)}</span>}
            {c.is_sample && <SampleBadge />}
            {c.lost_reason && <span className="truncate text-2xs text-fg-3">{tr(c.lost_reason)}</span>}
            {c.tags.slice(0, 2).map((t) => <Tag key={t}>{t}</Tag>)}{c.tags.length > 2 && <span className="tnum text-2xs text-fg-3">+{c.tags.length - 2}</span>}
          </span>
          {c.assigned_to && <Avatar name={members.find((m) => m.id === c.assigned_to)?.name} />}
        </div>)}
      {children}
    </div>
  );
}

/* ---------- phone ---------- */

function OneStage({ columns, members, write, loading, onMore, onMove, stage, onStage }: Shared & { stage: StageId; onStage: (s: StageId) => void }) {
  const tr = useTr();
  const at = columns.findIndex((c) => c.stage === stage);
  const c = columns[at] ?? columns[0]!;
  const s = stageById[c.stage];
  const step = useMemo(() => [columns[at - 1], columns[at + 1]], [columns, at]);
  return (
    <div>
      <div className="mb-3 flex items-center gap-1.5">
        <IconButton label={tr('Previous stage')} disabled={!step[0]} onClick={() => onStage(step[0]!.stage)} className="size-11 border border-line-strong"><ChevronLeft /></IconButton>
        <span className="relative flex h-11 min-w-0 flex-1 items-center gap-2 rounded-md border border-line-strong bg-slate px-3 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-violet-hi">
          <span className="size-2 shrink-0 rounded-full" style={{ background: s.color }} aria-hidden /><span className="truncate text-base font-medium">{tr(s.label)}</span><span className="tnum text-sm text-fg-3">{num(c.count)}</span><span className="tnum ml-auto text-sm text-fg-2">{c.value ? tr.money(c.value) : ''}</span>
          <select aria-label={tr('Stage to show')} value={c.stage} onChange={(e) => onStage(e.target.value as StageId)} className="absolute inset-0 w-full opacity-0">{STAGES.map((x) => <option key={x.id} value={x.id}>{tr(x.label)} ({columns.find((y) => y.stage === x.id)?.count ?? 0})</option>)}</select>
        </span>
        <IconButton label={tr('Next stage')} disabled={!step[1]} onClick={() => onStage(step[1]!.stage)} className="size-11 border border-line-strong"><ChevronRight /></IconButton>
      </div>
      {!c.items.length && <div className="panel"><Empty title={tr('No leads in {0}', tr(s.label))} /></div>}
      <ul className="flex flex-col gap-2">
        {c.items.map((card) => (
          <li key={card.id}><CardBody card={card} members={members}>
            {write && <div className="mt-2.5 flex items-center justify-between border-t border-line pt-2 text-xs text-fg-3">{tr('Move to')}<StagePicker className="[&>span]:h-8 [&>span]:px-2.5" stage={card.stage} label={tr('Move {0} to', card.name)} onPick={(to) => to !== card.stage && onMove(card, { stage: to, index: 0 })} /></div>}
          </CardBody></li>
        ))}
      </ul>
      {c.items.length < c.count && <Button className="mt-3 h-11 w-full" busy={loading === c.stage} onClick={() => onMore(c.stage)}>{tr('Show more')}</Button>}
    </div>
  );
}
