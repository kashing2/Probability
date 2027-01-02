'use client';
import { ChevronDown, ListFilter, X } from 'lucide-react';
import type * as GeoJSON from 'geojson';
import dynamic from 'next/dynamic';
import { useSearchParams } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { qs, useApi } from '@/lib/client';
import { num } from '@/lib/format';
import { inBbox, orderStops, type AreaShape, type Bbox, type LeadPoint, type LngLat, type OpenListing, type PlaceHit } from '@/lib/geo';
import { STAGES } from '@/lib/stages';
import { INDUSTRIES } from '@/lib/taxonomy';
import { useViewer } from '../shell';
import { Button, cx, ErrorNote, Input, Select, Skeleton, Spinner, useToast } from '../ui';
import type { MapHandle, Pick, View, ViewState } from './canvas';
import { AreaPanel, LeadCard, LeadRow, ListingCard, PresenceFilter, WEBSITE_FILTERS, type Territory } from './lists';
import { LayerSwitch, Legend, PlaceSearch } from './parts';
import { loadPlan, MAX_STOPS, NO_FILTERS, readUrl, storePlan, writeUrl, type Filters, type LeadCollection, type Plan, type Stop, type Tab } from './state';
import { VisitsPanel } from './visits';
import { useTr } from '../i18n';

// MapLibre needs a browser and weighs a megabyte, so it loads after the page and only here.
const MapCanvas = dynamic(() => import('./canvas'), { ssr: false, loading: () => <Loading /> });
function Loading() {
  const tr = useTr();
  return <div className="absolute inset-0 flex items-center justify-center bg-[#050609] text-sm text-fg-3"><Spinner className="mr-2" />{tr('Loading the map')}</div>;
}

const TABS: { id: Tab; label: string }[] = [{ id: 'filters', label: 'Layers' }, { id: 'view', label: 'In view' }, { id: 'area', label: 'Area' }, { id: 'visits', label: 'Visits' }];

export function MapWorkspace({ styleUrl, data }: { styleUrl: string | null; data: { version: number; listings: boolean; boundaries: boolean } }) {
  const tr = useTr();
  const { org, can } = useViewer();
  const toast = useToast();
  const params = useSearchParams();
  const [first] = useState(() => readUrl(new URLSearchParams(params.toString())));
  const map = useRef<MapHandle>(null);

  const [filters, setFilters] = useState<Filters>(first.filters);
  const [layers, setLayers] = useState(first.layers);
  const [area, setArea] = useState<AreaShape | null>(first.bbox ? { type: 'bbox', bbox: first.bbox } : null);
  const [placeId, setPlaceId] = useState<string | null>(first.place);
  const [offered, setOffered] = useState<PlaceHit | null>(null);
  const [view, setView] = useState<ViewState | null>(null);
  const [pick, setPick] = useState<Pick>(first.lead ? { kind: 'lead', ids: [first.lead] } : null);
  const [at, setAt] = useState(0);
  const [spot, setSpot] = useState<LngLat | null>(null);
  const [tab, setTab] = useState<Tab>(first.bbox || first.place ? 'area' : 'filters');
  const [sheet, setSheet] = useState(false);
  const [more, setMore] = useState(Object.entries(first.filters).some(([k, v]) => v && k !== 'industry' && k !== 'presence'));
  const [drawing, setDrawing] = useState(false);
  const [plan, setPlanState] = useState<Plan>({ stops: [], start: null });
  const [mapError, setMapError] = useState<string | null>(null);

  /* ---- data ---- */
  const leadQuery = qs({ industry: filters.industry, website_status: filters.website_status, stage: filters.stage, min_score: filters.min_score, max_score: filters.max_score });
  // Past the cap one response cannot hold every lead, so from then on only those in view are asked for.
  const [capped, setCapped] = useState(false);
  const capBox = capped && view ? view.bounds.join(',') : null;
  const leads = useApi<LeadCollection>(`/api/map/leads${leadQuery}${capBox ? `${leadQuery ? '&' : '?'}bbox=${capBox}` : ''}`, { onSuccess: (d) => { if (d.capped) setCapped(true); } });
  const territories = useApi<{ items: Territory[] }>('/api/territories');
  const outline = useApi<PlaceHit & { outline: GeoJSON.MultiPolygon | null }>(placeId ? `/api/geo/places/${encodeURIComponent(placeId)}` : null, { keepPreviousData: false });
  const points = useMemo<LeadPoint[]>(() => (leads.data?.features ?? []).map((f) => ({ ...f.properties, lng: f.geometry.coordinates[0]!, lat: f.geometry.coordinates[1]! })), [leads.data]);
  const byId = useMemo(() => new Map(points.map((l) => [l.id, l])), [points]);
  const visible = useMemo(() => (view ? points.filter((l) => inBbox(l, view.bounds)) : points), [points, view]);
  const listingParams = [filters.industry && `listing_industry=${filters.industry}`, filters.presence && `presence=${filters.presence}`].filter(Boolean).map((x) => `&${x}`).join('');
  const areaQuery = `${leadQuery ? `&${leadQuery.slice(1)}` : ''}${listingParams}`;

  const shape: AreaShape | null = placeId ? (outline.data?.bbox ? { type: 'place', id: placeId, name: outline.data.name, bbox: outline.data.bbox } : null) : area;
  const areaGeometry = useMemo<GeoJSON.Polygon | GeoJSON.MultiPolygon | null>(() => {
    if (placeId) return outline.data?.outline ?? null;
    if (area?.type !== 'bbox') return null;
    const [w, s, e, n] = area.bbox;
    return { type: 'Polygon', coordinates: [[[w, s], [e, s], [e, n], [w, n], [w, s]]] };
  }, [placeId, outline.data, area]);

  /* ---- plan ---- */
  // eslint-disable-next-line react-hooks/set-state-in-effect -- the stored plan exists only in the browser
  useEffect(() => { setPlanState(loadPlan(org.id)); }, [org.id]);
  const setPlan = (p: Plan) => { setPlanState(p); storePlan(org.id, p); };
  const inRoute = useMemo(() => new Set(plan.stops.map((s) => s.id)), [plan.stops]);
  const routePoints = useMemo<LngLat[]>(() => (plan.stops.length ? [...(plan.start ? [plan.start.at] : []), ...plan.stops.map((s): LngLat => [s.lng, s.lat])] : []), [plan]);
  const addStops = (items: LeadPoint[]) => {
    const fresh: Stop[] = items.filter((l) => !l.dnc && !l.sample && !inRoute.has(l.id)).map(({ id, name, lng, lat }) => ({ id, name, lng, lat }));
    const room = MAX_STOPS - plan.stops.length;
    if (!fresh.length) return;
    if (room <= 0) return toast(tr('A plan holds {0} stops. Schedule these first, or remove some.', MAX_STOPS), { tone: 'error' });
    setPlan({ ...plan, stops: orderStops([...plan.stops, ...fresh.slice(0, room)], plan.start?.at) });
    toast(fresh.length === 1 ? tr('{0} added to visits.', fresh[0]!.name) : tr('{0} stops added and put in order.', Math.min(room, fresh.length)), { action: { label: tr('View plan'), run: () => { setTab('visits'); setSheet(true); } } });
  };

  /* ---- address ---- */
  const camera: View | null = view ? { lng: view.lng, lat: view.lat, zoom: view.zoom } : first.view;
  const leadInUrl = pick?.kind === 'lead' ? (pick.ids[at] ?? null) : null;
  useEffect(() => {
    const t = setTimeout(() => writeUrl({ filters, layers, view: camera, area: placeId ? { type: 'place', id: placeId, name: '', bbox: [0, 0, 0, 0] } : area, lead: leadInUrl }), 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- camera is derived from view
  }, [filters, layers, view, area, placeId, leadInUrl]);

  /* ---- actions ---- */
  const patch = (f: Partial<Filters>) => { setCapped(false); setFilters((x) => ({ ...x, ...f })); };
  const select = (p: Pick) => { setPick(p); setAt(0); setSpot(null); if (p) setSheet(false); };
  const openLead = (l: { id: string; lng: number; lat: number }) => { select({ kind: 'lead', ids: [l.id] }); map.current?.fly([l.lng, l.lat], 14); if (!layers.leads) setLayers({ ...layers, leads: true }); };
  const openListing = (l: OpenListing) => { select({ kind: 'listing', ids: [l.id] }); setSpot([l.lng, l.lat]); map.current?.fly([l.lng, l.lat], 15.5); };
  const goTo = (h: PlaceHit) => {
    setOffered(h.bbox ? h : null);
    if (h.bbox) map.current?.fit(h.bbox, 14.5);
    else map.current?.fly([h.lng, h.lat], h.subtype === 'locality' ? 13 : 14.5);
  };
  const selectPlace = (h: PlaceHit) => { setOffered(null); setArea(null); setPlaceId(h.id); setTab('area'); setSheet(true); if (h.bbox) map.current?.fit(h.bbox, 14.5); };
  const selectBox = (b: Bbox) => { setPlaceId(null); setArea({ type: 'bbox', bbox: b.map((n) => +n.toFixed(5)) as Bbox }); setTab('area'); setSheet(true); if (innerWidth < 768) map.current?.fit(b, 16); };
  const clearArea = () => { setArea(null); setPlaceId(null); };
  const openTerritory = (t: Territory) => {
    const { area: a, filters: f, layers: l } = t.criteria;
    setFilters({ ...NO_FILTERS, ...f } as Filters);
    setLayers(l);
    if (a.type === 'place') { setArea(null); setPlaceId(a.id); } else { setPlaceId(null); setArea(a); }
    map.current?.fit(a.bbox, 14.5);
  };
  const saved = () => { void leads.mutate(); if (!layers.leads) setLayers((l) => ({ ...l, leads: true })); };
  const onView = (v: ViewState) => {
    setView((old) => (old && old.lng === v.lng && old.lat === v.lat && old.zoom === v.zoom && old.sampled?.total === v.sampled?.total && old.sampled?.shown === v.sampled?.shown ? old : v));
  };

  const lead = pick?.kind === 'lead' ? byId.get(pick.ids[at]!) : undefined;
  const lng = lead?.lng ?? spot?.[0], lat = lead?.lat ?? spot?.[1];
  const focus = useMemo<LngLat | null>(() => (pick && lng !== undefined && lat !== undefined ? [lng, lat] : null), [pick, lng, lat]);
  const active = Object.entries(filters).filter(([k, v]) => v && k !== 'presence').length;
  const zoomedOut = (view?.zoom ?? 0) < 13;

  const lists = {
    view: (
      <div className="min-h-0 flex-1 overflow-y-auto p-1.5">
        {leads.error ? <div className="p-1.5"><ErrorNote onRetry={() => void leads.mutate()}>{tr(leads.error.message)}</ErrorNote></div> : !leads.data ? <div className="space-y-2 p-1.5">{[0, 1, 2, 3].map((k) => <Skeleton key={k} className="h-9" />)}</div>
          : !points.length ? (<div className="space-y-3 px-3 py-6 text-center">
              <p className="text-sm font-medium">{active ? tr('No leads match these filters') : tr('No leads on the map yet')}</p>
              <p className="text-xs leading-5 text-fg-3">{active ? tr('Clear a filter to see more.') : tr('Turn on open listings to see businesses across Malaysia, then save the ones you want to work on.')}</p>
              {active ? <Button size="sm" onClick={() => patch(NO_FILTERS)}>{tr('Clear filters')}</Button> : !layers.listings && <Button size="sm" onClick={() => setLayers({ ...layers, listings: true })}>{tr('Show open listings')}</Button>}
            </div>) : (<>
              <p className="px-2 pb-1 pt-0.5 text-xs text-fg-3" aria-live="polite">{tr('{0} leads in view{1}', capBox ? num(leads.data.total) : tr('{0} of {1}', num(visible.length), num(leads.data.total)), leads.data.unlocated ? tr('. {0} without a location are not shown', num(leads.data.unlocated)) : '')}</p>
              <ul aria-label={tr('Leads in view')}>{visible.slice(0, 150).map((l) => <LeadRow key={l.id} lead={l} active={leadInUrl === l.id} inRoute={inRoute.has(l.id)} onOpen={() => openLead(l)} onAdd={can('leads.write') ? () => addStops([l]) : undefined} />)}</ul>
              {visible.length > 150 && <p className="px-2 py-2 text-xs text-fg-3">{tr('The top 150 by score. Zoom in to list the rest.')}</p>}
            </>)}
      </div>
    )
  };

  const card = pick?.kind === 'lead' ? <LeadCard key={pick.ids.join()} ids={pick.ids} at={at} onAt={setAt} points={byId} inRoute={inRoute} onAdd={(l) => addStops([l])} onClose={() => select(null)} />
    : pick ? <ListingCard key={pick.ids.join()} ids={pick.ids} at={at} onAt={(i) => { setAt(i); setSpot(null); }} onSaved={saved} onClose={() => select(null)} /> : null;

  return (
    <div className="relative flex h-[calc(100dvh-109px-env(safe-area-inset-bottom))] overflow-hidden md:h-dvh">
      <h1 className="sr-only">{tr('Business Map')}</h1>
      <aside aria-label={tr('Map tools')} className={cx('z-20 flex min-h-0 flex-col border-line bg-coal max-md:absolute max-md:inset-x-0 max-md:bottom-0 max-md:rounded-t-xl max-md:border-t md:w-[328px] md:shrink-0 md:border-r', sheet ? 'max-md:h-[64%]' : 'max-md:h-12')}>
        <div className="hidden p-3 pb-2 md:block"><PlaceSearch onPick={goTo} /></div>
        <div className={cx('border-line px-2 md:block md:border-b md:pb-2', tab === 'filters' && sheet ? 'order-2 overflow-y-auto pb-3 pt-2' : 'max-md:hidden')}>
          <LayerSwitch label={tr('My leads')} on={layers.leads} onChange={(v) => setLayers({ ...layers, leads: v })} detail={leads.data ? num(leads.data.total) : ''} />
          <LayerSwitch label={tr('Open listings')} on={layers.listings} onChange={(v) => setLayers({ ...layers, listings: v })} detail={data.listings ? '' : tr('Not loaded')} />
          {layers.listings && <PresenceFilter value={filters.presence} onChange={(v) => patch({ presence: v })} />}
          <div className="mt-1.5 flex gap-2 px-2">
            <Select aria-label={tr('Industry')} value={filters.industry} onChange={(e) => patch({ industry: e.target.value })}><option value="">{tr('Any industry')}</option>{INDUSTRIES.map((i) => <option key={i.id} value={i.id}>{tr(i.label.en)}</option>)}</Select>
            <Button aria-expanded={more} aria-label={tr('More lead filters')} onClick={() => setMore((o) => !o)} className="px-2.5"><ListFilter className="size-4" />{!!active && <span className="tnum">{active}</span>}</Button>
          </div>
          {more && (<div className="mt-2 space-y-2 px-2">
              <Select aria-label={tr('Website status')} value={filters.website_status} onChange={(e) => patch({ website_status: e.target.value })}>{WEBSITE_FILTERS.map(([v, l]) => <option key={v} value={v}>{tr(l)}</option>)}</Select>
              <Select aria-label={tr('Stage')} value={filters.stage} onChange={(e) => patch({ stage: e.target.value })}><option value="">{tr('Any stage')}</option>{STAGES.map((s) => <option key={s.id} value={s.id}>{tr(s.label)}</option>)}</Select>
              <div className="flex items-center gap-2 text-xs text-fg-3">
                {tr.rich('Score {0}to', <Input aria-label={tr('Lowest score')} type="number" inputMode="numeric" min={0} max={100} placeholder="0" value={filters.min_score} onChange={(e) => patch({ min_score: clampScore(e.target.value) })} />)}{' '}<Input aria-label={tr('Highest score')} type="number" inputMode="numeric" min={0} max={100} placeholder="100" value={filters.max_score} onChange={(e) => patch({ max_score: clampScore(e.target.value) })} />
              </div>
              <p className="text-2xs leading-4 text-fg-3">{tr('Website status, stage and score apply to your leads. Industry applies to both layers.')}</p>
              {!!active && <Button size="sm" variant="ghost" onClick={() => patch({ ...NO_FILTERS, presence: filters.presence })}>{tr('Clear filters')}</Button>}
            </div>)}
        </div>
        <div className="flex h-12 shrink-0 items-center border-line px-1.5 max-md:order-1 max-md:border-b md:h-10 md:border-b">
          <div role="tablist" aria-label={tr('Lists')} className="flex min-w-0 flex-1 gap-1">
            {TABS.map((t) => {
              const on = tab === t.id, desk = on || (t.id === 'view' && tab === 'filters');
              return (
                <button key={t.id} type="button" role="tab" aria-selected={on} onClick={() => { setSheet(on ? !sheet : true); setTab(t.id); }}
                  className={cx('h-7 rounded px-2.5 text-xs font-medium transition-colors max-md:h-10', t.id === 'filters' && 'md:hidden', on && sheet ? 'max-md:bg-steel max-md:text-fg' : 'max-md:text-fg-2', desk ? 'md:bg-steel md:text-fg' : 'md:text-fg-3 md:hover:text-fg')}>
                  {tr(t.label)}{t.id === 'visits' && !!plan.stops.length && <span className="tnum ml-1.5 text-fg-3">{plan.stops.length}</span>}
                </button>
              );
            })}
          </div>
          <button type="button" aria-label={sheet ? tr('Collapse panel') : tr('Expand panel')} onClick={() => setSheet((o) => !o)} className="flex size-10 items-center justify-center text-fg-3 md:hidden"><ChevronDown className={cx('size-5 transition-transform', !sheet && 'rotate-180')} /></button>
        </div>
        <div className={cx('min-h-0 flex-1 flex-col max-md:order-3', tab === 'view' ? 'flex' : tab === 'filters' ? 'hidden md:flex' : 'hidden', !sheet && 'max-md:hidden')}>{lists.view}</div>
        {tab === 'area' && (<div className={cx('flex min-h-0 flex-1 flex-col overflow-y-auto max-md:order-3', !sheet && 'max-md:hidden')}>
            {outline.error ? <div className="p-3"><ErrorNote onRetry={clearArea}>{tr('This place is no longer in the map data. Choose another area.')}</ErrorNote></div> : (<AreaPanel area={shape} query={areaQuery} territories={territories.data?.items} filters={Object.fromEntries(Object.entries(filters).filter(([, v]) => v))} layers={layers} drawing={drawing}
                activeId={pick ? (pick.ids[at] ?? null) : null} route={inRoute}
                onDraw={() => { setDrawing((d) => !d); setSheet(false); }} onUseView={() => { const b = map.current?.bounds(); if (b) selectBox(b); }} onPlace={selectPlace} onOpenTerritory={openTerritory} onClear={clearArea}
                onTerritoriesChanged={() => void territories.mutate()} onSaved={saved} onLead={openLead} onListing={openListing} onAdd={addStops} />)}
          </div>)}
        {tab === 'visits' && <div className={cx('flex min-h-0 flex-1 flex-col max-md:order-3', !sheet && 'max-md:hidden')}><VisitsPanel plan={plan} onPlan={setPlan} onOpen={openLead} mapCenter={() => map.current?.center() ?? null} /></div>}
      </aside>

      <div className="relative min-w-0 flex-1 max-md:absolute max-md:inset-x-0 max-md:bottom-12 max-md:top-0">
        <MapCanvas ref={map} styleUrl={styleUrl} version={data.version} initial={first.view} leads={leads.data ?? null} showLeads={layers.leads} showListings={layers.listings} listingQuery={listingParams} area={areaGeometry}
          route={routePoints} hasStart={!!plan.start} focus={focus} drawing={drawing} onDraw={(b) => { setDrawing(false); if (b) selectBox(b); }} onPick={select} onView={onView} onError={setMapError} />
        <div className="pointer-events-none absolute inset-x-3 top-3 z-10 flex flex-col items-start gap-2 md:right-14">
          <PlaceSearch onPick={goTo} className="pointer-events-auto w-[calc(100%-3rem)] shadow-xl shadow-black/60 md:hidden" />
          {mapError && <div className="pointer-events-auto max-w-md"><ErrorNote>{mapError}</ErrorNote></div>}
          {!data.boundaries && !styleUrl && <Note>{tr('The basemap is not loaded yet. An administrator can load it with a data sync, in Automation.')}</Note>}
          {drawing && <Note onClose={() => setDrawing(false)}>{tr('Drag across the map to select an area. Press Escape to cancel.')}</Note>}
          {offered && <Note onClose={() => setOffered(null)}><span className="font-medium text-fg">{offered.name}</span><Button size="sm" onClick={() => selectPlace(offered)}>{tr('Select this area')}</Button></Note>}
          {leads.data?.capped && <Note>{tr('Showing the {0} best of {1} leads in this view. Zoom in or filter to see the others.', num(leads.data.features.length), num(leads.data.total))}</Note>}
          {layers.listings && view?.sampled && <Note>{tr('Showing {0} of {1} open listings, an even sample. Zoom in to see all of them.', num(view.sampled.shown), num(view.sampled.total))}</Note>}
        </div>
        <div className="pointer-events-none absolute inset-x-3 bottom-3 z-10 flex flex-col items-start gap-2 max-md:bottom-8">
          <Legend leads={layers.leads} listings={layers.listings} density={zoomedOut} />
        </div>
        {card && <div className="pointer-events-none absolute z-10 max-md:inset-x-2 max-md:bottom-2 md:bottom-12 md:right-3">{card}</div>}
      </div>
    </div>
  );
}

const clampScore = (v: string) => (v === '' ? '' : String(Math.max(0, Math.min(100, Math.round(Number(v) || 0)))));
const Note = ({ children, onClose }: { children: React.ReactNode; onClose?: () => void }) => {
  const tr = useTr();
  return (
  <div role="status" className="pointer-events-auto flex min-h-9 max-w-md items-center gap-2.5 rounded-lg border border-line-strong bg-coal/95 py-1 pl-3 pr-1.5 text-xs text-fg-2">
    {children}{onClose && <button type="button" aria-label={tr('Dismiss')} onClick={onClose} className="flex size-7 items-center justify-center text-fg-3 hover:text-fg"><X className="size-3.5" /></button>}
  </div>
);
};
