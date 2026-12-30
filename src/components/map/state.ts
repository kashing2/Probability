'use client';
import type * as GeoJSON from 'geojson';
import type { AreaShape, Bbox, LeadPoint, LngLat, Presence } from '@/lib/geo';
import type { View } from './canvas';

/** Everything that decides what the map shows. It is mirrored in the address, so a map can be linked to and Back restores it. */
export interface Filters { industry: string; website_status: string; stage: string; min_score: string; max_score: string; presence: Presence | '' }
export const NO_FILTERS: Filters = { industry: '', website_status: '', stage: '', min_score: '', max_score: '', presence: '' };
export interface Layers { leads: boolean; listings: boolean }
export interface Stop { id: string; name: string; lng: number; lat: number }
export interface Start { at: LngLat; label: string }
export interface Plan { stops: Stop[]; start: Start | null }
export type Tab = 'filters' | 'view' | 'area' | 'visits';

export interface LeadCollection extends GeoJSON.FeatureCollection<GeoJSON.Point, Omit<LeadPoint, 'lng' | 'lat'>> { total: number; unlocated: number; capped: boolean }
export const MAX_STOPS = 30;

const numbers = (s: string | null, n: number) => {
  const v = s?.split(',').map(Number) ?? [];
  return v.length === n && v.every(Number.isFinite) ? v : null;
};
export function readUrl(p: URLSearchParams) {
  const filters = Object.fromEntries(Object.keys(NO_FILTERS).map((k) => [k, p.get(k) ?? ''])) as unknown as Filters;
  const at = numbers(p.get('at'), 3), box = numbers(p.get('area'), 4);
  const layers = p.get('layers');
  return {
    filters,
    layers: { leads: layers === null || layers.includes('leads'), listings: !!layers?.includes('listings') } as Layers,
    view: at ? ({ lat: at[0], lng: at[1], zoom: at[2] } as View) : null,
    bbox: box as Bbox | null,
    place: p.get('place'),
    lead: p.get('lead')
  };
}
export function writeUrl(o: { filters: Filters; layers: Layers; view: View | null; area: AreaShape | null; lead: string | null }) {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(o.filters)) if (v) p.set(k, v);
  if (!o.layers.leads || o.layers.listings) p.set('layers', [o.layers.leads && 'leads', o.layers.listings && 'listings'].filter(Boolean).join(',') || 'none');
  if (o.area?.type === 'bbox') p.set('area', o.area.bbox.map((n) => +n.toFixed(4)).join(','));
  if (o.area?.type === 'place') p.set('place', o.area.id);
  if (o.lead) p.set('lead', o.lead);
  if (o.view) p.set('at', `${o.view.lat.toFixed(4)},${o.view.lng.toFixed(4)},${o.view.zoom.toFixed(1)}`);
  const s = p.toString().replace(/%2C/g, ',');
  history.replaceState(history.state, '', s ? `?${s}` : location.pathname);
}

/** A half-planned route survives leaving the page. It stays in this browser until the visits are scheduled. */
const key = (org: string) => `scout.visits.${org}`;
export function loadPlan(org: string): Plan {
  try {
    const p = JSON.parse(localStorage.getItem(key(org)) ?? '') as Plan;
    if (Array.isArray(p.stops) && p.stops.every((s) => typeof s.id === 'string' && Number.isFinite(s.lng) && Number.isFinite(s.lat))) return { stops: p.stops.slice(0, MAX_STOPS), start: p.start ?? null };
  } catch { /* nothing stored, or not readable */ }
  return { stops: [], start: null };
}
export const storePlan = (org: string, p: Plan) => { try { localStorage.setItem(key(org), JSON.stringify(p)); } catch { /* private mode */ } };
