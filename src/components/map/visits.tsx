'use client';
import { ArrowDown, ArrowUp, ExternalLink, X } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { addDays, klDay } from '@/lib/dates';
import { dateTime } from '@/lib/format';
import { directionsLinks, haversine, orderStops, pathLength, type LngLat, type PlaceHit } from '@/lib/geo';
import type { VisitResult } from '@/server/map';
import { useViewer } from '../shell';
import { Button, buttonClass, cx, Empty, Field, IconButton, Input, Select, useToast } from '../ui';
import { PlaceSearch } from './parts';
import type { Plan, Stop } from './state';

const km = (n: number) => (n < 0.95 ? `${Math.round(n * 100) * 10} m` : `${n < 10 ? n.toFixed(1) : Math.round(n).toLocaleString('en-MY')} km`);
const clock = (m: number) => `${Math.floor(m / 60) % 12 || 12}:${String(m % 60).padStart(2, '0')} ${m < 720 ? 'am' : 'pm'}`;

/** Orders in-person visits by straight-line distance and turns them into follow-ups. Driving directions are left to Google Maps. */
export function VisitsPanel({ plan, onPlan, onOpen, mapCenter }: { plan: Plan; onPlan: (p: Plan) => void; onOpen: (s: Stop) => void; mapCenter: () => LngLat | null }) {
  const { can, org } = useViewer();
  const toast = useToast();
  const today = klDay();
  const [date, setDate] = useState(addDays(today, 1));
  const [start, setStart] = useState('09:30');
  const [every, setEvery] = useState('60');
  const [busy, setBusy] = useState(false);
  const [typing, setTyping] = useState(false);
  const [done, setDone] = useState<VisitResult[] | null>(null);
  const { stops } = plan;
  const points: LngLat[] = [...(plan.start ? [plan.start.at] : []), ...stops.map((s): LngLat => [s.lng, s.lat])];
  const total = pathLength(points);
  const best = stops.length > 1 ? orderStops(stops, plan.start?.at) : stops;
  const saving = total - pathLength([...(plan.start ? [plan.start.at] : []), ...best.map((s): LngLat => [s.lng, s.lat])]);
  const links = directionsLinks(points);
  const set = (next: Partial<Plan>) => { setDone(null); onPlan({ ...plan, ...next }); };
  const [h = 0, min = 0] = start.split(':').map(Number);
  const last = h * 60 + min + (stops.length - 1) * Number(every);
  const move = (i: number, d: number) => { const n = [...stops]; const [s] = n.splice(i, 1); n.splice(i + d, 0, s!); set({ stops: n }); };

  const schedule = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const r = await api<{ items: VisitResult[]; scheduled: number }>('/api/map/visits', { body: { date, start, every: Number(every), ids: stops.map((s) => s.id) } });
      const already = r.items.filter((x) => x.status === 'already').length, blocked = r.items.filter((x) => x.status === 'blocked').length;
      toast([r.scheduled ? `${r.scheduled} ${r.scheduled === 1 ? 'visit' : 'visits'} added to your follow-ups` : 'No new visits were added', already && `${already} already planned that day`, blocked && `${blocked} marked do not contact`].filter(Boolean).join(', ') + '.');
      setDone(r.items);
    } catch (x) { toast(errorText(x), { tone: 'error' }); }
    setBusy(false);
  };

  if (!stops.length) return <Empty title="No visits planned">Add leads from the list, a marker or a selected area. They are put in an order that keeps the distance short.</Empty>;
  return (
    <div className="min-h-0 flex-1 overflow-y-auto">
      <div className="space-y-2 border-b border-line p-3">
        <Field label="Start from">
          {(id) => typing ? (
            <PlaceSearch label="Start from a place" placeholder="Type a town or area" onClear={() => setTyping(false)} onPick={(h: PlaceHit) => { set({ start: { at: [h.lng, h.lat], label: h.name } }); setTyping(false); }} />
          ) : (
            <Select id={id} value={plan.start ? 'set' : ''} onChange={(e) => {
              const v = e.target.value;
              if (v === 'type') setTyping(true);
              else if (v === 'centre') { const c = mapCenter(); if (c) set({ start: { at: c, label: 'Map centre' } }); }
              else if (!v) set({ start: null });
            }}>
              <option value="">The first stop</option>
              {plan.start && <option value="set">{plan.start.label}</option>}
              <option value="centre">{plan.start?.label === 'Map centre' ? 'Move to the current map centre' : 'Map centre'}</option>
              <option value="type">A town or area</option>
            </Select>
          )}
        </Field>
        <div className="flex items-end justify-between gap-3">
          <p className="text-xs leading-4 text-fg-3"><span className="tnum text-base text-fg">{km(total)}</span> in straight lines<br />An estimate. Roads are longer.</p>
          <Button size="sm" disabled={saving < 0.05} onClick={() => set({ stops: best })}>{saving < 0.05 ? 'Shortest order found' : `Shorten by ${km(saving)}`}</Button>
        </div>
      </div>
      <ol aria-label="Visit order" className="p-1.5">
        {stops.map((s, i) => {
          const from = points[plan.start ? i : i - 1];
          return (
            <li key={s.id} className="flex items-center gap-1 rounded-md pr-1 hover:bg-slate">
              <button type="button" onClick={() => onOpen(s)} className="flex min-h-11 min-w-0 flex-1 items-center gap-2.5 px-2 py-1 text-left">
                <span className="tnum flex size-5 shrink-0 items-center justify-center rounded-full bg-fg text-2xs font-semibold text-ink">{i + 1}</span>
                <span className="min-w-0"><span className="block truncate text-sm leading-5">{s.name}</span>{from && <span className="tnum block text-2xs text-fg-3">{km(haversine(from, [s.lng, s.lat]))} from {i ? 'the last stop' : plan.start!.label}</span>}</span>
              </button>
              <IconButton label={`Move ${s.name} up`} disabled={!i} onClick={() => move(i, -1)} className="size-7"><ArrowUp /></IconButton>
              <IconButton label={`Move ${s.name} down`} disabled={i === stops.length - 1} onClick={() => move(i, 1)} className="size-7"><ArrowDown /></IconButton>
              <IconButton label={`Remove ${s.name}`} onClick={() => set({ stops: stops.filter((x) => x.id !== s.id) })} className="size-7"><X /></IconButton>
            </li>
          );
        })}
      </ol>
      <div className="space-y-3 border-t border-line p-3">
        <div className="flex flex-wrap gap-2">
          {links.map((l, i) => <a key={l} href={l} target="_blank" rel="noopener noreferrer" className={buttonClass('secondary', 'sm')}><ExternalLink className="size-3.5" aria-hidden />{links.length > 1 ? `Google Maps, part ${i + 1}` : 'Open in Google Maps'}</a>)}
          <Button size="sm" variant="ghost" onClick={() => set({ stops: [], start: plan.start })}>Clear all</Button>
        </div>
        {links.length > 1 && <p className="text-xs text-fg-3">Google Maps takes nine stops on the way at a time, so the route is split. Each part begins where the last one ends.</p>}
        {can('leads.write') && (
          <form onSubmit={schedule} className="space-y-3 border-t border-line pt-3">
            <div className="grid grid-cols-2 gap-2">
              <Field label="Date" className="col-span-2">{(id) => <Input id={id} type="date" required min={today} value={date} onChange={(e) => setDate(e.target.value)} />}</Field>
              <Field label="First visit">{(id) => <Input id={id} type="time" required value={start} onChange={(e) => setStart(e.target.value)} />}</Field>
              <Field label="Time per stop">{(id) => <Select id={id} value={every} onChange={(e) => setEvery(e.target.value)}>{[['30', '30 minutes'], ['45', '45 minutes'], ['60', '1 hour'], ['90', '1.5 hours'], ['120', '2 hours']].map(([v, l]) => <option key={v} value={v}>{l}</option>)}</Select>}</Field>
            </div>
            {stops.length > 1 && <p className={cx('text-xs', last >= 18 * 60 ? 'text-warn' : 'text-fg-3')}>{last >= 24 * 60 ? 'These visits run past midnight. Remove some stops or shorten the time per stop.' : `The last visit starts at ${clock(last)}.${last >= 18 * 60 ? ' Check that it is still open then.' : ''}`}</p>}
            <Button type="submit" variant="primary" busy={busy} disabled={last >= 24 * 60} className="w-full max-md:h-11">Schedule {stops.length === 1 ? 'the visit' : `${stops.length} visits`}</Button>
          </form>
        )}
        {done && (
          <div className="text-xs text-fg-2" role="status">
            <ul className="space-y-1">{done.map((x) => <li key={x.id} className="flex justify-between gap-3"><span className="truncate">{x.name}</span><span className="tnum shrink-0 text-fg-3">{x.status === 'blocked' ? x.reason : `${dateTime(x.due_at, org.timezone)}${x.status === 'already' ? ', already planned' : ''}`}</span></li>)}</ul>
            <Link href="/follow-ups" className="mt-2 inline-block text-fg underline underline-offset-2">Open follow-ups</Link>
          </div>
        )}
      </div>
    </div>
  );
}
