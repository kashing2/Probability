'use client';
import { Plus, RouteIcon, Trash2 } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { api, errorText, qs, useApi } from '@/lib/client';
import type { SaveResult } from '@/lib/discovery';
import { num, place as placeName } from '@/lib/format';
import { MARKER_IDS, MARKERS, PRESENCE, PRESENCE_IDS, type AreaShape, type AreaSummary, type LeadPoint, type OpenListing, type PlaceHit, type Presence } from '@/lib/geo';
import { stageById, type StageId } from '@/lib/stages';
import { categoryLabel, industryById, industryFor } from '@/lib/taxonomy';
import type { Business } from '@/lib/types';
import { SampleBadge, Score, SiteBadge, StageBadge } from '../lead';
import { useViewer } from '../shell';
import { Badge, Button, buttonClass, Checkbox, cx, Empty, ErrorNote, IconButton, Input, Segmented, Select, Skeleton, useToast } from '../ui';
import { MarkerGlyph, PresenceDot } from './parts';

export interface Territory { id: string; name: string; criteria: { area: AreaShape; filters: Record<string, string>; layers: { leads: boolean; listings: boolean } } }

/** One lead, the same in "In view" and in a selected area. The list is the keyboard route to every marker. */
export function LeadRow({ lead, active, inRoute, onOpen, onAdd }: { lead: LeadPoint; active: boolean; inRoute: boolean; onOpen: () => void; onAdd?: () => void }) {
  return (
    <li className={cx('group flex items-center gap-1 rounded-md pr-1', active ? 'bg-steel' : 'hover:bg-slate')}>
      <button type="button" onClick={onOpen} aria-current={active || undefined} className="flex min-h-11 min-w-0 flex-1 items-center gap-2.5 px-2 py-1.5 text-left">
        <MarkerGlyph cls={lead.cls} />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm leading-5">{lead.name}</span>
          <span className="block truncate text-2xs text-fg-3">{stageById[lead.stage as StageId].label}{lead.sample ? ', sample data' : ''}<span className="sr-only">, {MARKERS[lead.cls].label}</span></span>
        </span>
        <span className="tnum text-sm text-fg-2" title={lead.score === null ? 'Not scored' : `Opportunity ${lead.score} of 100`}>{lead.score ?? '–'}</span>
      </button>
      {onAdd && <IconButton label={lead.dnc ? 'Marked do not contact, so it cannot be visited' : lead.sample ? 'Sample data, so there is nothing to visit' : inRoute ? 'Already in the visit plan' : `Add ${lead.name} to the visit plan`} disabled={lead.dnc || lead.sample || inRoute} onClick={onAdd} className={cx(inRoute && 'text-fg-2')}>{inRoute ? <RouteIcon /> : <Plus />}</IconButton>}
    </li>
  );
}

const Tally = ({ items }: { items: { key: string; mark: React.ReactNode; label: string; n: number }[] }) => (
  <dl className="grid grid-cols-2 gap-x-4 gap-y-1">
    {items.map((x) => <div key={x.key} className="flex items-center gap-2 text-xs"><dt className="flex min-w-0 items-center gap-2 text-fg-2">{x.mark}<span className="truncate">{x.label}</span></dt><dd className="tnum ml-auto text-fg">{num(x.n)}</dd></div>)}
  </dl>
);
const SHORT = { high: 'High priority', moderate: 'Moderate', strong: 'Strong presence', unclear: 'Unclear' } as const;

export function AreaPanel(p: {
  area: AreaShape | null; query: string; territories: Territory[] | undefined; filters: Record<string, string>; layers: { leads: boolean; listings: boolean }; drawing: boolean; activeId: string | null; route: Set<string>;
  onDraw: () => void; onUseView: () => void; onPlace: (h: PlaceHit) => void; onOpenTerritory: (t: Territory) => void; onClear: () => void; onTerritoriesChanged: () => void; onSaved: () => void;
  onLead: (l: LeadPoint) => void; onListing: (l: OpenListing) => void; onAdd: (l: LeadPoint[]) => void;
}) {
  const { can } = useViewer();
  const toast = useToast();
  const [show, setShow] = useState<'leads' | 'listings'>('leads');
  const [naming, setNaming] = useState<string | null>(null);
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState(false);
  const url = p.area ? `/api/map/area${qs(p.area.type === 'place' ? { place: p.area.id } : { bbox: p.area.bbox })}${p.query}` : null;
  const { data, error, mutate, isValidating } = useApi<AreaSummary>(url, { onSuccess: () => setPicked(new Set()) });
  const regions = useApi<{ items: PlaceHit[] }>(p.area ? null : '/api/geo/regions');
  const [state, setState] = useState('');

  if (!p.area) {
    const states = regions.data?.items.filter((r) => r.subtype === 'region') ?? [];
    const districts = regions.data?.items.filter((r) => r.subtype === 'county' && r.state === state) ?? [];
    const choose = (id: string) => { const h = regions.data?.items.find((r) => r.id === id); if (h) p.onPlace(h); };
    return (
      <div className="space-y-5 p-3">
        <div className="space-y-2">
          <p className="text-xs text-fg-3">Choose an area to count and list what is inside it.</p>
          <div className="grid grid-cols-2 gap-2">
            <Button onClick={p.onDraw} aria-pressed={p.drawing} className={cx('max-md:h-11', p.drawing && 'border-violet-hi')}>{p.drawing ? 'Drag on the map' : 'Draw rectangle'}</Button>
            <Button onClick={p.onUseView} className="max-md:h-11">Use current view</Button>
          </div>
          {!!states.length && (
            <div className="grid grid-cols-2 gap-2">
              <Select aria-label="State" value={state} onChange={(e) => setState(e.target.value)}><option value="">State</option>{states.map((s) => <option key={s.id} value={s.state!}>{s.name}</option>)}</Select>
              <Select aria-label="District" disabled={!state} value="" onChange={(e) => choose(e.target.value)}>
                <option value="">{state ? 'Whole state or district' : 'District'}</option>
                {state && <option value={states.find((s) => s.state === state)?.id}>Whole state</option>}
                {districts.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}
              </Select>
            </div>
          )}
        </div>
        <div>
          <h3 className="mb-1 text-xs text-fg-2">Saved territories</h3>
          {!p.territories ? <Skeleton className="h-9" /> : !p.territories.length ? <p className="text-xs text-fg-3">None yet. Select an area, then save it to come back to it.</p> : (
            <ul>
              {p.territories.map((t) => (
                <li key={t.id} className="group flex items-center rounded-md hover:bg-slate">
                  <button type="button" onClick={() => p.onOpenTerritory(t)} className="min-h-9 min-w-0 flex-1 truncate px-2 text-left text-sm max-md:min-h-11">{t.name}</button>
                  {can('leads.write') && <IconButton label={`Delete territory ${t.name}`} onClick={async () => {
                    try { await api(`/api/territories/${t.id}`, { method: 'DELETE' }); p.onTerritoriesChanged(); toast(`Territory "${t.name}" deleted. The leads in it are unchanged.`); } catch (e) { toast(errorText(e), { tone: 'error' }); }
                  }}><Trash2 /></IconButton>}
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
    );
  }

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!naming?.trim()) return;
    setBusy(true);
    try {
      await api('/api/territories', { body: { name: naming, criteria: { area: p.area, filters: p.filters, layers: p.layers } } });
      p.onTerritoriesChanged(); setNaming(null); toast('Territory saved.');
    } catch (x) { toast(errorText(x), { tone: 'error' }); }
    setBusy(false);
  };
  const saveLeads = async () => {
    setBusy(true);
    try {
      const r = await api<SaveResult>('/api/discover/save', { body: { ids: [...picked] } });
      toast([r.created && `${r.created} saved as leads`, r.matched && `${r.matched} already in your database`].filter(Boolean).join(', ') + '.');
      setPicked(new Set()); await mutate(); p.onSaved();
    } catch (x) { toast(errorText(x), { tone: 'error' }); }
    setBusy(false);
  };
  const open = data?.listings.items.filter((l) => !l.lead_id) ?? [];
  const visitable = data?.leads.items.filter((l) => !l.dnc && !l.sample && !p.route.has(l.id)) ?? [];
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="space-y-3 border-b border-line p-3">
        <div className="flex items-start justify-between gap-2">
          <h3 className="min-w-0 truncate text-base leading-7">{p.area.type === 'place' ? p.area.name : 'Selected rectangle'}</h3>
          <div className="flex shrink-0 gap-1">
            {can('leads.write') && naming === null && <Button size="sm" onClick={() => setNaming(p.area!.type === 'place' ? p.area!.name : '')}>Save territory</Button>}
            <Button size="sm" variant="ghost" onClick={p.onClear}>Clear</Button>
          </div>
        </div>
        {naming !== null && (
          <form onSubmit={save} className="flex gap-2">
            <Input autoFocus aria-label="Territory name" placeholder="Territory name" value={naming} maxLength={120} onChange={(e) => setNaming(e.target.value)} onKeyDown={(e) => e.key === 'Escape' && setNaming(null)} />
            <Button type="submit" variant="primary" busy={busy} disabled={!naming.trim()}>Save</Button>
          </form>
        )}
        <Segmented label="Show" value={show} onChange={setShow} items={[{ id: 'leads', label: <>My leads <span className="tnum text-fg-3">{data ? num(data.leads.total) : ''}</span></> }, { id: 'listings', label: <>Open listings <span className="tnum text-fg-3">{data ? num(data.listings.total) : ''}</span></> }]} />
        {error && <ErrorNote onRetry={() => void mutate()}>{error.message}</ErrorNote>}
        {!data && !error && <Skeleton className="h-10" />}
        {data && (show === 'leads'
          ? data.leads.total > 0 && <Tally items={MARKER_IDS.map((k) => ({ key: k, mark: <MarkerGlyph cls={k} />, label: SHORT[k], n: data.leads.classes[k] }))} />
          : <Tally items={[...PRESENCE_IDS.map((k) => ({ key: k, mark: <PresenceDot presence={k} />, label: PRESENCE[k].label, n: data.listings.presence[k] })), { key: 'saved', mark: <span className="size-2.5" />, label: 'Already saved', n: data.listings.saved }]} />)}
      </div>
      {data && (
        <div className={cx('min-h-0 flex-1 overflow-y-auto p-1.5 transition-opacity', isValidating && 'opacity-60')}>
          {show === 'leads' ? (data.leads.total ? (
            <>
              {can('leads.write') && !!visitable.length && <div className="px-1.5 pb-1"><Button size="sm" variant="ghost" onClick={() => p.onAdd(visitable)}><RouteIcon className="size-3.5" />Plan visits to {visitable.length === 1 ? 'this lead' : visitable.length > 30 ? 'the top 30' : `these ${visitable.length}`}</Button></div>}
              <ul aria-label="Leads in this area">{data.leads.items.map((l) => <LeadRow key={l.id} lead={l} active={p.activeId === l.id} inRoute={p.route.has(l.id)} onOpen={() => p.onLead(l)} onAdd={can('leads.write') ? () => p.onAdd([l]) : undefined} />)}</ul>
              {data.leads.total > data.leads.items.length && <p className="px-2 py-2 text-xs text-fg-3">The first {num(data.leads.items.length)} of {num(data.leads.total)} by score.</p>}
            </>
          ) : <Empty title="No leads here yet">Switch to open listings to find businesses in this area, then save the ones worth a look.</Empty>)
            : data.listings.total ? (
              <>
                {can('leads.write') && !!open.length && (
                  <div className="flex items-center justify-between gap-2 px-2 pb-1">
                    <Checkbox label={picked.size ? `${picked.size} selected` : 'Select all shown'} checked={!!picked.size && picked.size === open.length} onChange={(e) => setPicked(new Set(e.target.checked ? open.map((l) => l.id) : []))} />
                    <Button size="sm" variant={picked.size ? 'primary' : 'secondary'} disabled={!picked.size} busy={busy} onClick={saveLeads}>Save as leads</Button>
                  </div>
                )}
                <ul aria-label="Open listings in this area">
                  {data.listings.items.map((l) => (
                    <li key={l.id} className={cx('flex items-center gap-1 rounded-md pl-2', p.activeId === l.id ? 'bg-steel' : 'hover:bg-slate')}>
                      {can('leads.write') && <input type="checkbox" aria-label={`Select ${l.name}`} disabled={!!l.lead_id} checked={picked.has(l.id)} className="size-4 shrink-0 accent-violet disabled:opacity-30"
                        onChange={() => setPicked((s) => { const n = new Set(s); if (!n.delete(l.id)) n.add(l.id); return n; })} />}
                      <button type="button" onClick={() => p.onListing(l)} className="flex min-h-11 min-w-0 flex-1 items-center gap-2.5 px-1.5 py-1.5 text-left">
                        <PresenceDot presence={l.presence} />
                        <span className="min-w-0 flex-1"><span className="block truncate text-sm leading-5">{l.name}</span><span className="block truncate text-2xs text-fg-3">{categoryLabel(l.category)}, {PRESENCE[l.presence].label.toLowerCase()}</span></span>
                        {l.lead_id && <Badge>Saved</Badge>}
                      </button>
                    </li>
                  ))}
                </ul>
                {data.listings.total > data.listings.items.length && <p className="px-2 py-2 text-xs leading-4 text-fg-3">The first {data.listings.items.length} of {num(data.listings.total)}: those without a listed website first, then by how sure the source is.</p>}
              </>
            ) : <Empty title="No open listings here">Nothing in the dataset matches these filters in this area.</Empty>}
        </div>
      )}
    </div>
  );
}

/* ---------- cards ---------- */

const shell = 'pointer-events-auto w-full rounded-xl border border-line-strong bg-graphite p-3.5 shadow-2xl shadow-black/70 md:w-80';
const Pager = ({ n, at, onAt }: { n: number; at: number; onAt: (i: number) => void }) => n > 1 ? (
  <div className="mb-2 flex items-center justify-between text-xs text-fg-3"><span>{at + 1} of {n} at this spot</span>
    <span className="flex gap-1"><Button size="sm" variant="ghost" disabled={!at} onClick={() => onAt(at - 1)}>Previous</Button><Button size="sm" variant="ghost" disabled={at === n - 1} onClick={() => onAt(at + 1)}>Next</Button></span></div>
) : null;
const Close = ({ onClose }: { onClose: () => void }) => <Button size="sm" variant="ghost" onClick={onClose}>Close</Button>;

export function LeadCard({ ids, at, onAt, points, inRoute, onAdd, onClose }: { ids: string[]; at: number; onAt: (i: number) => void; points: Map<string, LeadPoint>; inRoute: Set<string>; onAdd: (l: LeadPoint) => void; onClose: () => void }) {
  const { can } = useViewer();
  const id = ids[at]!;
  const { data, error } = useApi<{ business: Business }>(`/api/businesses/${id}`, { keepPreviousData: false });
  const l = points.get(id);
  const b = data?.business;
  if (!l) return null;
  return (
    <section aria-label="Selected lead" className={shell}>
      <Pager n={ids.length} at={at} onAt={onAt} />
      <h2 className="text-base leading-5">{l.name}</h2>
      <p className="mt-0.5 text-xs text-fg-3">{b ? [industryById.get(b.industry ?? '')?.label.en, placeName(b)].filter(Boolean).join(', ') : error ? 'Details could not be loaded.' : ' '}</p>
      <div className="mt-3 flex items-center justify-between gap-3"><Score value={l.score} confidence={b?.score_confidence} /><span className="flex items-center gap-1.5 text-xs text-fg-2"><MarkerGlyph cls={l.cls} />{MARKERS[l.cls].label}</span></div>
      <div className="mt-2.5 flex flex-wrap gap-1.5"><StageBadge stage={l.stage as StageId} />{b && <SiteBadge status={b.website_status} listed={!!b.website_url} />}{l.sample && <SampleBadge />}</div>
      {l.dnc && <p className="mt-2 text-xs text-[#ffb3b5]">Marked do not contact. It cannot be added to a visit plan.</p>}
      <div className="mt-3.5 flex flex-wrap items-center gap-2">
        <Link href={`/leads/${id}`} className={buttonClass('primary', 'sm')}>Open lead</Link>
        {can('leads.write') && !l.dnc && !l.sample && <Button size="sm" disabled={inRoute.has(id)} onClick={() => onAdd(l)}>{inRoute.has(id) ? 'In visit plan' : 'Add to visits'}</Button>}
        <span className="ml-auto"><Close onClose={onClose} /></span>
      </div>
    </section>
  );
}

interface ListingDetail extends OpenListing { websites: string[]; socials: string[]; phones: string[]; emails: string[]; address: string | null; locality: string | null; postcode: string | null; state: string | null; confidence: number; source_updated_at: string | null; release: string }
const host = (u: string) => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch { return u; } };
export function ListingCard({ ids, at, onAt, onSaved, onClose }: { ids: string[]; at: number; onAt: (i: number) => void; onSaved: () => void; onClose: () => void }) {
  const { can } = useViewer();
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  const id = ids[at]!;
  const { data: l, error, mutate } = useApi<ListingDetail>(`/api/map/listings/${encodeURIComponent(id)}`, { keepPreviousData: false });
  const save = async () => {
    setBusy(true);
    try {
      const r = await api<SaveResult>('/api/discover/save', { body: { ids: [id] } });
      toast(r.created ? 'Saved as a lead.' : 'This business was already in your database. The listing was attached to it.');
      await mutate(); onSaved();
    } catch (e) { toast(errorText(e), { tone: 'error' }); }
    setBusy(false);
  };
  const link = (u: string) => <a key={u} href={u} target="_blank" rel="noopener noreferrer nofollow" className="block truncate text-fg underline decoration-line-strong underline-offset-2 hover:decoration-fg">{host(u)}</a>;
  const none = <span className="text-fg-3">None listed</span>;
  const industry = l && industryById.get(industryFor(l.category, l.name) ?? '')?.label.en;
  return (
    <section aria-label="Selected open listing" className={shell}>
      <Pager n={ids.length} at={at} onAt={onAt} />
      {error ? <ErrorNote>{error.message}</ErrorNote> : !l ? <div className="space-y-2"><Skeleton className="h-5 w-2/3" /><Skeleton className="h-24" /></div> : (
        <>
          <h2 className="text-base leading-5">{l.name}</h2>
          <p className="mt-0.5 text-xs text-fg-3">{categoryLabel(l.category)}{industry && `, ${industry}`}</p>
          <dl className="mt-3 grid grid-cols-[4.75rem_minmax(0,1fr)] gap-x-2 gap-y-1.5 text-xs [&_dt]:text-fg-3">
            <dt>Website</dt><dd className="min-w-0">{l.websites.length ? l.websites.slice(0, 2).map(link) : none}</dd>
            <dt>Social</dt><dd className="min-w-0">{l.socials.length ? l.socials.slice(0, 3).map(link) : none}</dd>
            <dt>Phone</dt><dd>{l.phones.length ? l.phones.slice(0, 2).join(', ') : none}</dd>
            <dt>Address</dt><dd>{[l.address, l.postcode, l.locality].filter(Boolean).join(', ') || none}</dd>
            <dt>Source</dt><dd className="text-fg-2">Overture Maps {l.release}, {Math.round(l.confidence * 100)}% confidence that it exists</dd>
          </dl>
        </>
      )}
      <div className="mt-3.5 flex items-center gap-2">
        {l && (l.lead_id ? <Link href={`/leads/${l.lead_id}`} className={buttonClass('primary', 'sm')}>Open lead</Link> : can('leads.write') && <Button size="sm" variant="primary" busy={busy} onClick={save}>Save as lead</Button>)}
        <span className="ml-auto"><Close onClose={onClose} /></span>
      </div>
    </section>
  );
}

/* ---------- filters ---------- */

export const WEBSITE_FILTERS = [['', 'Any website status'], ['verified', 'Website verified'], ['not_found', 'Not found after search'], ['unavailable', 'Temporarily unavailable'], ['inaccessible', 'Inaccessible'], ['unknown', 'Status unknown']] as const;
export function PresenceFilter({ value, onChange }: { value: Presence | ''; onChange: (v: Presence | '') => void }) {
  return (
    <div role="group" aria-label="Open listings by web presence" className="flex flex-wrap gap-1 pb-1 pl-8">
      {PRESENCE_IDS.map((k) => (
        <button key={k} type="button" aria-pressed={value === k} onClick={() => onChange(value === k ? '' : k)} className={cx('inline-flex h-6 items-center gap-1.5 rounded px-1.5 text-2xs transition-colors max-md:h-9 max-md:px-2.5 max-md:text-xs', value === k ? 'bg-steel text-fg' : value ? 'text-fg-3 hover:text-fg' : 'text-fg-2 hover:bg-slate')}>
          <PresenceDot presence={k} />{PRESENCE[k].label}
        </button>
      ))}
    </div>
  );
}
