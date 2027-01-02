import type { ExpressionSpecification, LayerSpecification, StyleSpecification } from 'maplibre-gl';
import { ATTRIBUTION, DATA_EDGE, MARKERS, PRESENCE, type MarkerClass } from '@/lib/geo';

/** Cartographic palette: near-black sea, graphite land, hairlines one step apart, so the data is the brightest thing on the map. */
const C = {
  sea: '#050609', shelf: '#101827', land: '#1a1a20', abroad: '#0e0f13', coast: '#424b5c', border: '#565664', state: '#42424f', district: '#2b2b35',
  motorway: '#6a6a7c', trunk: '#4d4d5b', primary: '#3b3b47', secondary: '#2e2e37', halo: '#0a0a0d', town: '#c9c9d3', area: '#8f8f9b', stateName: '#8a8a99', seaName: '#3d4a60', abroadName: '#565662'
};

/** Labels are drawn from the page's own fonts. No glyph server is contacted: MapLibre rasterises locally when a style names none. */
export interface Fonts { regular: string[]; medium: string[]; italic: string[] }
export function readFonts(): Fonts {
  const own = getComputedStyle(document.documentElement).getPropertyValue('--font-geist-sans').split(',')[0]?.replace(/["']/g, '').trim() || 'sans-serif';
  // The first name only tells MapLibre the weight. It matches no font, so the real family after it is used.
  return { regular: [own], medium: ['Scout Medium', own], italic: ['Scout Italic', own] };
}

/** [zoom, value, zoom, value, ...] */
const zoom = (...stops: number[]): ExpressionSpecification => ['interpolate', ['exponential', 1.5], ['zoom'], ...stops] as unknown as ExpressionSpecification;
const linear = (...stops: (number | string)[]): ExpressionSpecification => ['interpolate', ['linear'], ['zoom'], ...stops] as unknown as ExpressionSpecification;

export const SEAS: [string, number, number][] = [['South China Sea', 107.6, 5.2], ['Strait of Malacca', 99.55, 3.75], ['Sulu Sea', 119.2, 7.6]];

export function baseStyle(origin: string, version: number, f: Fonts, label: ExpressionSpecification = ['get', 'name']): StyleSpecification {
  const line = (id: string, filter: ExpressionSpecification, color: string, width: ExpressionSpecification, o: { source?: string; minzoom?: number; opacity?: ExpressionSpecification; dash?: number[]; blur?: number } = {}): LayerSpecification => ({
    id, type: 'line', source: 'base', 'source-layer': o.source ?? 'roads', filter, minzoom: o.minzoom ?? 0, layout: { 'line-join': 'round', 'line-cap': o.dash ? 'butt' : 'round' },
    paint: { 'line-color': color, 'line-width': width, ...(o.opacity ? { 'line-opacity': o.opacity } : {}), ...(o.dash ? { 'line-dasharray': o.dash } : {}), ...(o.blur ? { 'line-blur': o.blur } : {}) }
  });
  const kind = (k: string): ExpressionSpecification => ['==', ['get', 'kind'], k];
  const cls = (k: string): ExpressionSpecification => ['==', ['get', 'class'], k];
  const halo = { 'text-halo-color': C.halo, 'text-halo-width': 1.4, 'text-halo-blur': 0.4 };
  const [w, s, e, n] = DATA_EDGE;
  return {
    version: 8,
    sources: {
      base: { type: 'vector', tiles: [`${origin}/api/tiles/base/{z}/{x}/{y}?v=${version}`], minzoom: 0, maxzoom: 14, attribution: ATTRIBUTION },
      edge: { type: 'geojson', data: { type: 'Polygon', coordinates: [[[w, s], [e, s], [e, n], [w, n], [w, s]]] } },
      seas: { type: 'geojson', data: { type: 'FeatureCollection', features: SEAS.map(([name, x, y]) => ({ type: 'Feature', properties: { name }, geometry: { type: 'Point', coordinates: [x, y] } })) } }
    },
    layers: [
      { id: 'sea', type: 'background', paint: { 'background-color': C.sea } },
      // A faint shelf along the coast lifts the land off the sea.
      line('shelf', kind('coast'), C.shelf, zoom(4, 5, 8, 14, 12, 26), { source: 'lines', opacity: linear(4, 0.9, 10, 0.7, 13, 0), blur: 8 }),
      { id: 'land', type: 'fill', source: 'base', 'source-layer': 'land', paint: { 'fill-color': ['case', ['get', 'own'], C.land, C.abroad], 'fill-antialias': false } },
      line('district', kind('district'), C.district, linear(8, 0.5, 12, 1.2), { source: 'lines', minzoom: 8 }),
      line('coast', kind('coast'), C.coast, linear(4, 0.5, 10, 0.9), { source: 'lines', opacity: linear(4, 0.8, 12, 0.6) }),
      line('secondary', cls('secondary'), C.secondary, zoom(11, 0.4, 14, 2, 18, 12), { minzoom: 11 }),
      line('primary', cls('primary'), C.primary, zoom(9, 0.4, 12, 1.1, 14, 2.6, 18, 16), { minzoom: 9 }),
      line('trunk', cls('trunk'), C.trunk, zoom(7, 0.4, 10, 1, 14, 3.2, 18, 20), { minzoom: 7, opacity: linear(7, 0.5, 9, 1) }),
      line('motorway', cls('motorway'), C.motorway, zoom(6, 0.5, 10, 1.3, 14, 4, 18, 24), { minzoom: 6, opacity: linear(6, 0.6, 9, 1) }),
      line('state', kind('state'), C.state, linear(4, 0.6, 8, 1.1, 12, 1.8), { source: 'lines' }),
      line('border', kind('border'), C.border, linear(4, 0.8, 10, 1.6), { source: 'lines', dash: [4, 2.5] }),
      // Neighbouring land is cut off where the data ends. A soft band turns the cut into a fade.
      { id: 'edge', type: 'line', source: 'edge', maxzoom: 7, paint: { 'line-color': C.sea, 'line-width': zoom(4, 90, 7, 300), 'line-blur': zoom(4, 60, 7, 180), 'line-opacity': linear(6.4, 1, 7, 0) } },
      {
        id: 'sea-names', type: 'symbol', source: 'seas', maxzoom: 9,
        layout: { 'text-field': label, 'text-font': f.italic, 'text-size': linear(4, 11, 8, 16), 'text-letter-spacing': 0.16, 'text-max-width': 7, 'text-line-height': 1.5 }, paint: { 'text-color': C.seaName }
      },
      {
        id: 'road-names', type: 'symbol', source: 'base', 'source-layer': 'roads', minzoom: 13, filter: ['has', 'name'],
        layout: { 'symbol-placement': 'line', 'text-field': ['get', 'name'], 'text-font': f.regular, 'text-size': linear(13, 9.5, 17, 13), 'symbol-spacing': 420, 'text-max-angle': 30, 'text-padding': 12 },
        paint: { 'text-color': '#777783', ...halo }
      },
      {
        id: 'road-refs', type: 'symbol', source: 'base', 'source-layer': 'roads', minzoom: 9, maxzoom: 15, filter: ['all', ['has', 'ref'], ['in', ['get', 'class'], ['literal', ['motorway', 'trunk']]], ['<=', ['length', ['get', 'ref']], 5]],
        layout: { 'symbol-placement': 'line', 'text-field': ['get', 'ref'], 'text-font': f.medium, 'text-size': 9, 'symbol-spacing': 380, 'text-rotation-alignment': 'viewport', 'text-padding': 24 },
        paint: { 'text-color': '#8a8a97', 'text-halo-color': '#26262f', 'text-halo-width': 2.5 }
      }
    ]
  };
}

// Kuala Lumpur and Putrajaya are cities as well as territories, so they are labelled once, as towns.
/** Place names sit above the density of open listings and below markers. Only for our own basemap: others bring theirs. */
export function labelLayers(f: Fonts, label: ExpressionSpecification = ['get', 'name']): LayerSpecification[] {
  const halo = { 'text-halo-color': C.halo, 'text-halo-width': 1.5, 'text-halo-blur': 0.3 };
  const kinds = (...k: string[]): ExpressionSpecification => ['in', ['get', 'kind'], ['literal', k]];
  const rank: ExpressionSpecification = ['-', 0, ['get', 'rank']];
  const shown: ExpressionSpecification = ['<=', ['get', 'minz'], ['+', ['zoom'], 0.4]];
  return [
    {
      id: 'areas', type: 'symbol', source: 'base', 'source-layer': 'labels', minzoom: 11, filter: ['all', kinds('area'), shown],
      layout: { 'text-field': label, 'text-font': f.regular, 'text-size': linear(11, 10, 16, 13), 'text-max-width': 7, 'symbol-sort-key': rank, 'text-padding': 8 }, paint: { 'text-color': C.area, ...halo }
    },
    {
      id: 'districts', type: 'symbol', source: 'base', 'source-layer': 'labels', minzoom: 8.6, maxzoom: 11, filter: kinds('district'),
      layout: { 'text-field': label, 'text-font': f.italic, 'text-size': linear(8, 10, 11, 13), 'text-letter-spacing': 0.1, 'text-max-width': 7, 'symbol-sort-key': rank, 'text-padding': 10 }, paint: { 'text-color': '#666673', ...halo }
    },
    {
      id: 'towns', type: 'symbol', source: 'base', 'source-layer': 'labels', maxzoom: 15.5, filter: ['all', kinds('town'), shown],
      layout: {
        'text-field': label, 'text-font': f.medium, 'symbol-sort-key': rank, 'text-max-width': 8, 'text-padding': 5,
        'text-size': ['interpolate', ['linear'], ['zoom'], 5, ['case', ['>', ['get', 'rank'], 6000], 12.5, 10.5], 9, ['case', ['>', ['get', 'rank'], 6000], 16, ['>', ['get', 'rank'], 800], 12.5, 11], 13, ['case', ['>', ['get', 'rank'], 6000], 20, ['>', ['get', 'rank'], 800], 15, 12]],
        'icon-image': ['step', ['zoom'], 'town-dot', 9.5, ''], // Beside its dot when small. Later centred, or moved clear of a cluster that covers the centre.
        'text-variable-anchor-offset': ['step', ['zoom'], ['literal', ['left', [0.55, 0], 'right', [-0.55, 0], 'bottom', [0, -0.5], 'top', [0, 0.5]]], 9.5, ['literal', ['center', [0, 0], 'top', [0, 1.5], 'bottom', [0, -1.5], 'left', [1.7, 0], 'right', [-1.7, 0]]]],
        'text-justify': 'auto', 'icon-padding': 0
      } as never,
      paint: { 'text-color': ['case', ['>', ['get', 'rank'], 800], C.town, '#a2a2ae'], ...halo }
    },
    {
      id: 'states', type: 'symbol', source: 'base', 'source-layer': 'labels', maxzoom: 8.6, filter: ['all', kinds('state'), ['!', ['in', ['get', 'name'], ['literal', ['Kuala Lumpur', 'Putrajaya']]]]],
      layout: { 'text-field': label, 'text-font': f.regular, 'text-size': linear(4, 9.5, 8, 17), 'text-letter-spacing': 0.18, 'text-max-width': 6, 'text-variable-anchor-offset': ['center', [0, 0], 'top', [0, 2], 'bottom', [0, -2]], 'symbol-sort-key': rank, 'text-padding': 3 },
      paint: { 'text-color': C.stateName, 'text-opacity': linear(7.6, 1, 8.6, 0), ...halo }
    },
    {
      id: 'countries', type: 'symbol', source: 'base', 'source-layer': 'labels', maxzoom: 9, filter: kinds('country'),
      layout: { 'text-field': label, 'text-font': f.regular, 'text-size': linear(4, 10, 8, 14), 'text-letter-spacing': 0.18 }, paint: { 'text-color': C.abroadName, ...halo }
    }
  ];
}

/* ---------- listings ---------- */

const presenceOf = (o: Record<'none' | 'social_only' | 'website', unknown>) => ['match', ['get', 'presence'], 'none', o.none, 'social_only', o.social_only, o.website] as unknown as ExpressionSpecification;

/** Counts look like lights seen from above: one hue, brighter and larger with more businesses. Single listings are coloured by presence. */
export const listingLayers = (f: Fonts): { below: LayerSpecification[]; above: LayerSpecification[] } => {
  const weight = (lo: number, mid: number, hi: number): ExpressionSpecification => ['interpolate', ['linear'], ['ln', ['get', 'n']], 0, lo, 3, mid, 7, hi] as unknown as ExpressionSpecification;
  return {
    below: [
      {
        id: 'cells-glow', type: 'circle', source: 'places', 'source-layer': 'cells', maxzoom: 13,
        paint: { 'circle-color': '#3f74b8', 'circle-blur': 1, 'circle-opacity': ['interpolate', ['linear'], ['zoom'], 4, weight(0, 0.05, 0.2), 8, weight(0, 0.1, 0.34)], 'circle-radius': ['interpolate', ['linear'], ['zoom'], 4, weight(1, 5, 15), 8, weight(2, 8, 22)], 'circle-pitch-alignment': 'map' }
      },
      {
        id: 'cells', type: 'circle', source: 'places', 'source-layer': 'cells', maxzoom: 13,
        paint: { 'circle-color': ['interpolate', ['linear'], ['ln', ['get', 'n']], 0, '#3a5f92', 2.5, '#6b9bd6', 5, '#b5d2f5', 7, '#f2f7ff'], 'circle-opacity': weight(0.55, 0.8, 0.95), 'circle-radius': ['interpolate', ['linear'], ['zoom'], 4, weight(0.7, 1, 1.9), 9, weight(0.9, 1.5, 2.8), 12.9, weight(1.3, 2.6, 5)] }
      }
    ],
    above: [
      {
        id: 'listings', type: 'circle', source: 'places', 'source-layer': 'listings', minzoom: 13,
        layout: { 'circle-sort-key': presenceOf({ none: 2, social_only: 1, website: 0 }) },
        paint: {
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, presenceOf({ none: 2.3, social_only: 1.9, website: 1.9 }), 17, presenceOf({ none: 5.5, social_only: 4.8, website: 4.8 })],
          // A listed website is drawn hollow, so the three states differ in form as well as in brightness.
          'circle-color': presenceOf({ none: PRESENCE.none.color, social_only: PRESENCE.social_only.color, website: C.land }),
          'circle-stroke-color': presenceOf({ none: C.sea, social_only: C.sea, website: '#7b8aa3' }), 'circle-stroke-width': ['interpolate', ['linear'], ['zoom'], 13, 0.6, 17, presenceOf({ none: 1, social_only: 1, website: 1.6 })]
        }
      },
      {
        id: 'listing-names', type: 'symbol', source: 'places', 'source-layer': 'listings', minzoom: 16.4,
        layout: { 'text-field': ['get', 'name'], 'text-font': f.regular, 'text-size': 11, 'text-variable-anchor': ['left', 'right', 'top', 'bottom'], 'text-radial-offset': 0.8, 'text-max-width': 9, 'text-justify': 'auto', 'text-padding': 4 },
        paint: { 'text-color': '#a9a9b6', 'text-halo-color': C.halo, 'text-halo-width': 1.3 }
      }
    ]
  };
};

/* ---------- leads ---------- */

const share = (k: MarkerClass): ExpressionSpecification => ['to-string', ['max', ['case', ['>', ['get', k], 0], 1, 0], ['round', ['*', 12, ['/', ['get', k], ['get', 'point_count']]]]]];
export const CLUSTER_PROPERTIES = Object.fromEntries((Object.keys(MARKERS) as MarkerClass[]).map((k) => [k, ['+', ['case', ['==', ['get', 'cls'], k], 1, 0]]]));

export function leadLayers(f: Fonts): LayerSpecification[] {
  const icon: ExpressionSpecification = ['concat', 'pin|', ['get', 'cls'], ['case', ['get', 'sample'], '|sample', ['get', 'dnc'], '|dnc', '']];
  const size = linear(5, 0.72, 12, 0.9, 16, 1.1);
  return [
    {
      id: 'clusters', type: 'symbol', source: 'leads', filter: ['has', 'point_count'],
      layout: {
        'icon-image': ['concat', 'cluster|', share('high'), '|', share('moderate'), '|', share('strong'), '|', share('unclear')],
        'icon-size': ['step', ['get', 'point_count'], 0.82, 10, 0.95, 100, 1.12, 1000, 1.32], 'icon-allow-overlap': true, 'text-allow-overlap': true,
        'text-field': ['number-format', ['get', 'point_count'], { locale: 'en' }], 'text-font': f.medium, 'text-size': ['step', ['get', 'point_count'], 11.5, 1000, 11, 10000, 10]
      },
      paint: { 'text-color': '#f4f4f6' }
    },
    { id: 'leads', type: 'symbol', source: 'leads', filter: ['!', ['has', 'point_count']], layout: { 'icon-image': icon, 'icon-size': size, 'icon-allow-overlap': true, 'icon-ignore-placement': true, 'symbol-sort-key': ['coalesce', ['get', 'score'], -1] } },
    {
      id: 'lead-names', type: 'symbol', source: 'leads', minzoom: 13.5, filter: ['!', ['has', 'point_count']],
      layout: { 'text-field': ['get', 'name'], 'text-font': f.medium, 'text-size': 11.5, 'text-variable-anchor': ['left', 'right', 'top', 'bottom'], 'text-radial-offset': 1.1, 'text-max-width': 9, 'text-justify': 'auto', 'symbol-sort-key': ['-', 0, ['coalesce', ['get', 'score'], -1]] },
      paint: { 'text-color': '#ececf1', 'text-halo-color': C.halo, 'text-halo-width': 1.6 }
    },
    { id: 'focus', type: 'symbol', source: 'focus', layout: { 'icon-image': 'focus', 'icon-allow-overlap': true, 'icon-ignore-placement': true, 'icon-size': size } }
  ];
}

export const areaLayers: LayerSpecification[] = [
  { id: 'area-mask', type: 'fill', source: 'area', filter: ['==', ['get', 'role'], 'mask'], paint: { 'fill-color': '#030304', 'fill-opacity': 0.58, 'fill-antialias': false } },
  { id: 'area-line', type: 'line', source: 'area', filter: ['==', ['get', 'role'], 'outline'], layout: { 'line-join': 'round' }, paint: { 'line-color': '#a566ff', 'line-width': 1.6 } }
];
export const routeLayers = (f: Fonts): LayerSpecification[] => [
  { id: 'route-under', type: 'line', source: 'route', filter: ['==', ['geometry-type'], 'LineString'], layout: { 'line-join': 'round', 'line-cap': 'round' }, paint: { 'line-color': C.sea, 'line-width': 5, 'line-opacity': 0.8 } },
  { id: 'route', type: 'line', source: 'route', filter: ['==', ['geometry-type'], 'LineString'], layout: { 'line-join': 'round' }, paint: { 'line-color': '#e8e8ee', 'line-width': 1.6, 'line-dasharray': [3, 2] } },
  {
    id: 'route-stops', type: 'symbol', source: 'route', filter: ['==', ['geometry-type'], 'Point'],
    layout: { 'icon-image': 'stop', 'icon-allow-overlap': true, 'text-allow-overlap': true, 'text-field': ['get', 'label'], 'text-font': f.medium, 'text-size': 11 }, paint: { 'text-color': '#0b0b0d' }
  }
];

/* ---------- icons, drawn at 2x ---------- */

const RATIO = 2;
function draw(size: number, paint: (g: CanvasRenderingContext2D, c: number) => void): ImageData {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size * RATIO;
  const g = canvas.getContext('2d', { willReadFrequently: true })!;
  g.scale(RATIO, RATIO);
  paint(g, size / 2);
  return g.getImageData(0, 0, canvas.width, canvas.height);
}
function shape(g: CanvasRenderingContext2D, kind: (typeof MARKERS)[MarkerClass]['shape'], c: number, r: number) {
  g.beginPath();
  if (kind === 'diamond') {
    const d = r * 1.24;
    g.moveTo(c, c - d); g.lineTo(c + d, c); g.lineTo(c, c + d); g.lineTo(c - d, c); g.closePath();
  } else if (kind === 'square') g.roundRect(c - r * 0.92, c - r * 0.92, r * 1.84, r * 1.84, r * 0.3);
  else g.arc(c, c, r, 0, Math.PI * 2);
}
/** Draws any image the layers ask for by name: "pin|high|sample", "cluster|3|2|1|6", "focus", "stop" or "town-dot". */
export function drawIcon(id: string): { data: ImageData; pixelRatio: number } | null {
  const [type, ...p] = id.split('|');
  const wrap = (data: ImageData) => ({ data, pixelRatio: RATIO });
  if (type === 'town-dot') return wrap(draw(6, (g, c) => { g.fillStyle = '#9a9aa8'; g.beginPath(); g.arc(c, c, 1.7, 0, 7); g.fill(); }));
  if (type === 'stop') return wrap(draw(24, (g, c) => { g.fillStyle = '#050506'; g.beginPath(); g.arc(c, c, 11.5, 0, 7); g.fill(); g.fillStyle = '#f4f4f6'; g.beginPath(); g.arc(c, c, 9.5, 0, 7); g.fill(); }));
  if (type === 'focus') return wrap(draw(44, (g, c) => { g.strokeStyle = '#050506'; g.lineWidth = 5; g.beginPath(); g.arc(c, c, 16, 0, 7); g.stroke(); g.strokeStyle = '#a566ff'; g.lineWidth = 2.5; g.stroke(); }));
  if (type === 'pin') {
    const m = MARKERS[p[0] as MarkerClass];
    if (!m) return null;
    return wrap(draw(30, (g, c) => {
      const ring = m.shape === 'ring';
      g.lineJoin = 'round';
      g.globalAlpha = p[1] === 'dnc' ? 0.5 : 1;
      shape(g, m.shape, c, 8); g.strokeStyle = '#050506'; g.lineWidth = 4; g.stroke();
      if (ring) { shape(g, m.shape, c, 6.4); g.fillStyle = '#121215'; g.fill(); g.strokeStyle = m.color; g.lineWidth = 3; g.stroke(); }
      else { shape(g, m.shape, c, 8); g.fillStyle = m.color; g.fill(); }
      // Sample records carry a pale dashed outline, so invented data is never mistaken for a real lead.
      if (p[1] === 'sample') { g.setLineDash([2.6, 2]); g.strokeStyle = '#e6c37a'; g.lineWidth = 1.5; g.beginPath(); g.arc(c, c, 12.6, 0, 7); g.stroke(); }
      if (p[1] === 'dnc') { g.globalAlpha = 1; g.strokeStyle = '#f4f4f6'; g.lineWidth = 1.8; g.beginPath(); g.moveTo(c - 6, c + 6); g.lineTo(c + 6, c - 6); g.stroke(); }
    }));
  }
  if (type === 'cluster') {
    const parts = (Object.keys(MARKERS) as MarkerClass[]).map((k, i) => ({ color: MARKERS[k].color, n: Number(p[i]) || 0 })).filter((x) => x.n);
    const total = parts.reduce((s, x) => s + x.n, 0);
    return wrap(draw(44, (g, c) => {
      g.fillStyle = '#050506'; g.beginPath(); g.arc(c, c, 19.5, 0, 7); g.fill();
      g.fillStyle = '#17171c'; g.beginPath(); g.arc(c, c, 14.5, 0, 7); g.fill();
      let a = -Math.PI / 2;
      const gap = parts.length > 1 ? 0.1 : 0;
      g.lineWidth = 3;
      for (const x of parts) {
        const sweep = (x.n / total) * Math.PI * 2;
        g.strokeStyle = x.color; g.beginPath(); g.arc(c, c, 16.4, a + gap / 2, a + sweep - gap / 2); g.stroke();
        a += sweep;
      }
    }));
  }
  return null;
}
