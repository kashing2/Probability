'use client';
import {
  AttributionControl, GeolocateControl, Map as GLMap, NavigationControl, ScaleControl, setWorkerUrl,
  type ExpressionSpecification, type GeoJSONSource, type LngLatBoundsLike, type MapGeoJSONFeature, type StyleSpecification, type VectorTileSource
} from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import type * as GeoJSON from 'geojson';
import { useEffect, useImperativeHandle, useRef, type Ref } from 'react';
import { ATTRIBUTION, HOME_BOUNDS, MAX_BOUNDS, type Bbox, type LngLat } from '@/lib/geo';
import { STATE_NAMES } from '@/lib/format';
import { PLACES_ZH } from '@/lib/i18n/places';
import { useTr, type RichTr } from '../i18n';
import { areaLayers, baseStyle, CLUSTER_PROPERTIES, drawIcon, labelLayers, leadLayers, listingLayers, readFonts, routeLayers, SEAS } from './style';

// Bundled with the app and served from this origin, as the content security policy requires.
setWorkerUrl(new URL('maplibre-gl/dist/maplibre-gl-worker.mjs', import.meta.url).href);

export interface View { lng: number; lat: number; zoom: number }
/** All of Malaysia does not fit a phone, and its middle is open sea. Start on the peninsula, one swipe from Sabah and Sarawak. */
const NARROW_BOUNDS: Bbox = [99.6, 1.2, 104.6, 6.8];
export interface ViewState extends View { bounds: Bbox; /** Set when crowded tiles show a sample of their listings. */ sampled: { shown: number; total: number } | null }
export type Pick = { kind: 'lead'; ids: string[] } | { kind: 'listing'; ids: string[] } | null;
export interface MapHandle {
  fit(b: Bbox, maxZoom?: number): void;
  fly(p: LngLat, zoom?: number): void;
  bounds(): Bbox | null;
  center(): LngLat | null;
}
interface Props {
  ref?: Ref<MapHandle>;
  styleUrl: string | null;
  version: number;
  initial: View | null;
  leads: GeoJSON.FeatureCollection | null;
  showLeads: boolean;
  showListings: boolean;
  /** Query string that filters the listing tiles, starting with "&" when not empty. */
  listingQuery: string;
  /** Outline of the selected area. Everything outside it is dimmed. */
  area: GeoJSON.Polygon | GeoJSON.MultiPolygon | null;
  route: LngLat[];
  /** True when the first route point is a start rather than a visit. */
  hasStart: boolean;
  focus: LngLat | null;
  drawing: boolean;
  onDraw: (b: Bbox | null) => void;
  onPick: (p: Pick) => void;
  onView: (v: ViewState) => void;
  onError: (message: string) => void;
}

/** Chinese names where there is a common one. Everything else keeps the name on the signposts. */
const placeLabel = (tr: RichTr): ExpressionSpecification => (tr.locale === 'en' ? ['get', 'name'] : ['match', ['get', 'name'], ...[...new Set([...Object.keys(PLACES_ZH), ...Object.values(STATE_NAMES), ...SEAS.map((x) => x[0])])].flatMap((n) => [n, tr(n)]), ['get', 'name']] as unknown as ExpressionSpecification);

const empty: GeoJSON.FeatureCollection = { type: 'FeatureCollection', features: [] };
const boundsOf = (m: GLMap): Bbox => { const b = m.getBounds(); return [b.getWest(), b.getSouth(), b.getEast(), b.getNorth()]; };
const rectangle = (a: { lng: number; lat: number }, b: { lng: number; lat: number }): Bbox => [Math.min(a.lng, b.lng), Math.min(a.lat, b.lat), Math.max(a.lng, b.lng), Math.max(a.lat, b.lat)];
export const bboxPolygon = ([w, s, e, n]: Bbox): GeoJSON.Polygon => ({ type: 'Polygon', coordinates: [[[w, s], [e, s], [e, n], [w, n], [w, s]]] });

function areaData(g: Props['area']): GeoJSON.FeatureCollection {
  if (!g) return empty;
  const outer = g.type === 'Polygon' ? [g.coordinates[0]!] : g.coordinates.map((p) => p[0]!);
  return {
    type: 'FeatureCollection',
    features: [
      { type: 'Feature', properties: { role: 'mask' }, geometry: { type: 'Polygon', coordinates: [[[60, -40], [160, -40], [160, 40], [60, 40], [60, -40]], ...outer] } },
      { type: 'Feature', properties: { role: 'outline' }, geometry: g }
    ]
  };
}

export default function MapCanvas({ ref, ...p }: Props) {
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<GLMap | null>(null);
  const ready = useRef(false);
  const tileUrl = useRef('');
  const drawn = useRef(false);
  const tr = useTr();
  const live = useRef(p);
  useEffect(() => { live.current = p; });

  /** Pushes the current props into the style. Runs once the style is ready, and again whenever a prop changes. */
  const sync = useRef({
    leads: () => {
      const m = map.current!;
      (m.getSource('leads') as GeoJSONSource).setData(live.current.leads ?? empty);
      for (const id of ['clusters', 'leads', 'lead-names']) m.setLayoutProperty(id, 'visibility', live.current.showLeads ? 'visible' : 'none');
    },
    listings: () => {
      const m = map.current!;
      const { showListings, version, listingQuery } = live.current;
      const tiles = [`${location.origin}/api/tiles/places/{z}/{x}/{y}?v=${version}${listingQuery}`];
      if (tileUrl.current !== tiles[0]) (m.getSource('places') as VectorTileSource).setTiles(tiles);
      tileUrl.current = tiles[0]!;
      for (const id of ['cells-glow', 'cells', 'listings', 'listing-names']) m.setLayoutProperty(id, 'visibility', showListings ? 'visible' : 'none');
    },
    area: () => (map.current!.getSource('area') as GeoJSONSource).setData(areaData(live.current.area)),
    route: () => {
      const { route, hasStart } = live.current;
      (map.current!.getSource('route') as GeoJSONSource).setData({
        type: 'FeatureCollection',
        features: [
          ...(route.length > 1 ? [{ type: 'Feature' as const, properties: {}, geometry: { type: 'LineString' as const, coordinates: route } }] : []),
          ...route.map((c, i) => ({ type: 'Feature' as const, properties: { label: hasStart ? (i ? String(i) : 'S') : String(i + 1) }, geometry: { type: 'Point' as const, coordinates: c } }))
        ]
      });
    },
    focus: () => (map.current!.getSource('focus') as GeoJSONSource).setData(live.current.focus ? { type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: live.current.focus } } : empty)
  });

  useEffect(() => {
    const fonts = readFonts();
    const { styleUrl, version, initial } = live.current;
    let m: GLMap;
    try {
      m = new GLMap({
        container: box.current!, attributionControl: false, minZoom: 4.2, maxZoom: 18.5, maxBounds: MAX_BOUNDS as LngLatBoundsLike, dragRotate: false, pitchWithRotate: false, fadeDuration: 150,
        ...(initial ? { center: [initial.lng, initial.lat] as LngLat, zoom: initial.zoom } : { bounds: (box.current!.clientWidth < 640 ? NARROW_BOUNDS : HOME_BOUNDS) as LngLatBoundsLike, fitBoundsOptions: { padding: 24 } }),
        ...(styleUrl ? {} : { style: baseStyle(location.origin, version, fonts, placeLabel(tr)) }),
        locale: {
          'Map.Title': tr('Map'), 'NavigationControl.ZoomIn': tr('Zoom in'), 'NavigationControl.ZoomOut': tr('Zoom out'), 'GeolocateControl.FindMyLocation': tr('Find my location'),
          'GeolocateControl.LocationNotAvailable': tr('Location not available'), 'AttributionControl.ToggleAttribution': tr('Toggle attribution')
        },
        localIdeographFontFamily: "'PingFang SC', 'Noto Sans SC', 'Microsoft YaHei', sans-serif"
      });
    } catch {
      live.current.onError('This browser cannot draw the map because WebGL is not available. The lists still work.');
      return;
    }
    map.current = m;
    // An external style keeps its layers but not its glyph server: all labels are drawn from local fonts.
    if (styleUrl) m.setStyle(styleUrl, { transformStyle: (_prev, next): StyleSpecification => { const { glyphs: _g, ...rest } = next; return rest; } });
    m.setMissingStyleImageResolver(async (id) => {
      const icon = drawIcon(id);
      if (icon && !m.hasImage(id)) m.addImage(id, icon.data, { pixelRatio: icon.pixelRatio });
    });
    m.touchZoomRotate.disableRotation();
    m.keyboard.disableRotation();
    m.addControl(new AttributionControl({ compact: matchMedia('(max-width: 767px)').matches, ...(styleUrl ? { customAttribution: ATTRIBUTION } : {}) }), 'bottom-right');
    m.addControl(new ScaleControl({ maxWidth: 90, unit: 'metric' }), 'bottom-right');
    m.addControl(new GeolocateControl({ positionOptions: { enableHighAccuracy: true }, showUserLocation: true }), 'top-right');
    m.addControl(new NavigationControl({ showCompass: false }), 'top-right');

    m.on('style.load', () => {
      const s = listingLayers(fonts);
      tileUrl.current = `${location.origin}/api/tiles/places/{z}/{x}/{y}?v=${version}${live.current.listingQuery}`;
      m.addSource('places', { type: 'vector', tiles: [tileUrl.current], minzoom: 0, maxzoom: 15, promoteId: 'id' });
      m.addSource('leads', { type: 'geojson', data: empty, cluster: true, clusterRadius: 42, clusterMaxZoom: 13, clusterProperties: CLUSTER_PROPERTIES, promoteId: 'id' });
      for (const id of ['area', 'route', 'focus']) m.addSource(id, { type: 'geojson', data: empty });
      for (const l of [...s.below, ...(styleUrl ? [] : labelLayers(fonts, placeLabel(tr))), ...s.above, ...areaLayers, ...routeLayers(fonts).slice(0, 2), ...leadLayers(fonts), ...routeLayers(fonts).slice(2)]) m.addLayer(l);
      ready.current = true;
      Object.values(sync.current).forEach((f) => f());
    });

    const report = () => {
      const c = m.getCenter();
      let shown = 0, total = 0;
      if (ready.current && live.current.showListings && m.getZoom() >= 13)
        for (const f of m.querySourceFeatures('places', { sourceLayer: 'meta' })) { shown += f.properties.shown as number; total += f.properties.total as number; }
      live.current.onView({ lng: c.lng, lat: c.lat, zoom: m.getZoom(), bounds: boundsOf(m), sampled: shown < total ? { shown, total } : null });
    };
    m.on('moveend', report);
    m.on('idle', report);

    const leadsAt = (pt: { x: number; y: number }, pad: number) => m.queryRenderedFeatures([[pt.x - pad, pt.y - pad], [pt.x + pad, pt.y + pad]], { layers: ['clusters', 'leads'] });
    m.on('click', async (e) => {
      if (live.current.drawing || drawn.current || !ready.current) return;
      const coarse = matchMedia('(pointer: coarse)').matches ? 12 : 4;
      const hits = live.current.showLeads ? leadsAt(e.point, coarse) : [];
      const cluster = hits.find((f) => f.layer.id === 'clusters');
      const leads = [...new Set(hits.filter((f) => f.layer.id === 'leads').map((f) => String(f.properties.id)))];
      if (leads.length) return live.current.onPick({ kind: 'lead', ids: leads });
      if (cluster) {
        const zoom = await (m.getSource('leads') as GeoJSONSource).getClusterExpansionZoom(cluster.properties.cluster_id as number);
        m.easeTo({ center: (cluster.geometry as GeoJSON.Point).coordinates as LngLat, zoom: Math.min(zoom + 0.4, 17) });
        return;
      }
      if (live.current.showListings) {
        const near = m.queryRenderedFeatures([[e.point.x - coarse, e.point.y - coarse], [e.point.x + coarse, e.point.y + coarse]], { layers: ['listings'] });
        const d = (f: MapGeoJSONFeature) => { const q = m.project((f.geometry as GeoJSON.Point).coordinates as LngLat); return Math.hypot(q.x - e.point.x, q.y - e.point.y); };
        const ids = [...new Set(near.sort((a, b) => d(a) - d(b)).map((f) => String(f.properties.id)))].slice(0, 20);
        if (ids.length) return live.current.onPick({ kind: 'listing', ids });
      }
      live.current.onPick(null);
    });
    m.on('mousemove', (e) => {
      if (!ready.current || live.current.drawing) return;
      const over = (live.current.showLeads && leadsAt(e.point, 2).length) || (live.current.showListings && m.getZoom() >= 13 && m.queryRenderedFeatures([[e.point.x - 3, e.point.y - 3], [e.point.x + 3, e.point.y + 3]], { layers: ['listings'] }).length);
      m.getCanvas().style.cursor = over ? 'pointer' : '';
    });
    m.on('error', (e) => { if (!/abort/i.test(e.error?.message ?? '')) console.warn('[map]', e.error?.message); });
    return () => {
      ready.current = false;
      map.current = null;
      m.remove();
    };
  }, [tr]);

  useEffect(() => { if (ready.current) sync.current.leads(); }, [p.leads, p.showLeads]);
  useEffect(() => { if (ready.current) sync.current.listings(); }, [p.showListings, p.listingQuery, p.version]);
  useEffect(() => { if (ready.current) sync.current.area(); }, [p.area]);
  useEffect(() => { if (ready.current) sync.current.route(); }, [p.route, p.hasStart]);
  useEffect(() => { if (ready.current) sync.current.focus(); }, [p.focus]);

  /* Dragging out a rectangle, with a mouse, pen or finger. */
  useEffect(() => {
    const m = map.current;
    if (!p.drawing || !m) return;
    const el = m.getCanvasContainer(), redraw = sync.current.area;
    m.dragPan.disable();
    m.getCanvas().style.cursor = 'crosshair';
    let from: { x: number; y: number } | null = null;
    const at = (e: PointerEvent) => { const r = el.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top }; };
    const box = (e: PointerEvent) => { const q = at(e); return rectangle(m.unproject([from!.x, from!.y]), m.unproject([q.x, q.y])); };
    const down = (e: PointerEvent) => { if (e.button) return; e.preventDefault(); e.stopPropagation(); from = at(e); el.setPointerCapture(e.pointerId); };
    const move = (e: PointerEvent) => { if (from && ready.current) (m.getSource('area') as GeoJSONSource).setData(areaData(bboxPolygon(box(e)))); };
    const up = (e: PointerEvent) => {
      if (!from) return;
      const q = at(e);
      const b = Math.hypot(q.x - from.x, q.y - from.y) > 12 ? box(e) : null;
      from = null;
      // The browser sends a click after the release, which would open whatever lies under the corner.
      drawn.current = true;
      setTimeout(() => { drawn.current = false; }, 100);
      live.current.onDraw(b);
    };
    const key = (e: KeyboardEvent) => e.key === 'Escape' && live.current.onDraw(null);
    el.addEventListener('pointerdown', down, true);
    el.addEventListener('pointermove', move);
    el.addEventListener('pointerup', up);
    document.addEventListener('keydown', key);
    el.style.touchAction = 'none';
    return () => {
      m.dragPan.enable();
      m.getCanvas().style.cursor = '';
      el.style.touchAction = '';
      el.removeEventListener('pointerdown', down, true);
      el.removeEventListener('pointermove', move);
      el.removeEventListener('pointerup', up);
      document.removeEventListener('keydown', key);
      if (ready.current) redraw();
    };
  }, [p.drawing]);

  useImperativeHandle(ref, () => ({
    // On a phone the lists cover the lower part of the map, so an area is fitted above them.
    fit: (b, maxZoom = 15) => {
      const el = map.current?.getContainer();
      if (el) map.current!.fitBounds(b as LngLatBoundsLike, { padding: el.clientWidth < 640 ? { top: 76, left: 24, right: 24, bottom: el.clientHeight * 0.62 } : 48, maxZoom, duration: 700 });
    },
    fly: (c, zoom) => map.current?.easeTo({ center: c, zoom: Math.max(map.current.getZoom(), zoom ?? 0), duration: 600 }),
    bounds: () => (map.current ? boundsOf(map.current) : null),
    center: () => { const c = map.current?.getCenter(); return c ? [+c.lng.toFixed(6), +c.lat.toFixed(6)] : null; }
  }), []);

  // MapLibre sets its own position on the element it fills, so the frame around it does the placing.
  return <div className="absolute inset-0 bg-[#050609] [&_.maplibregl-ctrl-scale]:!border-fg-3 [&_.maplibregl-ctrl-scale]:!bg-transparent [&_.maplibregl-ctrl-scale]:!text-2xs [&_.maplibregl-ctrl-scale]:!text-fg-3"><div ref={box} className="size-full" /></div>;
}
