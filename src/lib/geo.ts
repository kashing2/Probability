/** Pure map logic shared by the server, the browser and the tests. No I/O. */

export type LngLat = [lng: number, lat: number];
export type Bbox = [west: number, south: number, east: number, north: number];

/** Malaysia with a margin, where the land data stops, and how far the map pans. */
export const HOME_BOUNDS: Bbox = [99.3, 0.7, 119.6, 7.6];
export const DATA_EDGE: Bbox = [97.5, -1.2, 121.4, 9.5];
export const MAX_BOUNDS: Bbox = [88, -12, 131, 20];
export const ATTRIBUTION = '<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">© OpenStreetMap contributors</a>, <a href="https://overturemaps.org" target="_blank" rel="noopener">Overture Maps Foundation</a>';

/* ---------- markers ---------- */

export type MarkerClass = 'high' | 'moderate' | 'strong' | 'unclear';
/** Each class has its own shape as well as its colour, so the map still reads without colour vision. */
export const MARKERS: Record<MarkerClass, { label: string; hint: string; color: string; shape: 'diamond' | 'circle' | 'square' | 'ring' }> = {
  high: { label: 'High-priority opportunity', hint: 'Score 70 or more', color: '#f0555a', shape: 'diamond' },
  moderate: { label: 'Moderate opportunity', hint: 'Score 50 to 69', color: '#f0963c', shape: 'circle' },
  strong: { label: 'Strong digital presence', hint: 'Verified website that tests well, or a score under 50', color: '#3fb27f', shape: 'square' },
  unclear: { label: 'Not enough evidence', hint: 'Low or no score and no verified website', color: '#9a9aa6', shape: 'ring' }
};
export const MARKER_IDS = Object.keys(MARKERS) as MarkerClass[];

/** A high score always wins: it means a real problem was measured, whatever the other tests say. */
export function markerClass(b: { score: number | null; website_status: string; digital_maturity: number | null }): MarkerClass {
  const s = b.score;
  if (s !== null && s >= 70) return 'high';
  if (b.website_status === 'verified' && ((b.digital_maturity ?? 0) >= 70 || (s !== null && s < 50))) return 'strong';
  if (s !== null && s >= 50) return 'moderate';
  return 'unclear';
}

export type Presence = 'website' | 'social_only' | 'none';
/** What the open dataset lists for a business. "None listed" is an absence in the source, not proof there is no website. */
export const PRESENCE: Record<Presence, { label: string; color: string }> = {
  none: { label: 'None listed', color: '#f2f5ff' },
  social_only: { label: 'Social only', color: '#5fa3dc' },
  website: { label: 'Website listed', color: '#566379' }
};
export const PRESENCE_IDS = Object.keys(PRESENCE) as Presence[];

/* ---------- distance and visit order ---------- */

const RAD = Math.PI / 180;
/** Great-circle distance in kilometres. */
export function haversine(a: LngLat, b: LngLat) {
  const dLat = (b[1] - a[1]) * RAD, dLng = (b[0] - a[0]) * RAD;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a[1] * RAD) * Math.cos(b[1] * RAD) * Math.sin(dLng / 2) ** 2;
  return 12742 * Math.asin(Math.min(1, Math.sqrt(h)));
}
export const pathLength = (pts: LngLat[]) => pts.reduce((sum, p, i) => (i ? sum + haversine(pts[i - 1]!, p) : 0), 0);

/**
 * Visiting order for an open route: nearest neighbour, then 2-opt until no swap shortens it. With a start point the
 * route begins there; without one, every stop is tried as the first. Straight-line distance only: roads are not considered.
 */
export function orderStops<T extends { lng: number; lat: number }>(stops: T[], start?: LngLat | null): T[] {
  if (stops.length < 2) return [...stops];
  const at = (s: T): LngLat => [s.lng, s.lat];
  const improve = (route: T[]) => {
    const pts: LngLat[] = [...(start ? [start] : []), ...route.map(at)];
    const fixed = start ? 1 : 0;
    const d = (i: number, j: number) => (i < 0 || j >= pts.length ? 0 : haversine(pts[i]!, pts[j]!));
    for (let again = true, guard = 0; again && guard < 60; guard++) {
      again = false;
      for (let i = fixed; i < pts.length - 1; i++)
        for (let j = i + 1; j < pts.length; j++)
          if (d(i - 1, j) + d(i, j + 1) < d(i - 1, i) + d(j, j + 1) - 1e-9) {
            // Reverse i..j in both lists, so the points keep matching their stops.
            for (let a = i, b = j; a < b; a++, b--) {
              [pts[a], pts[b]] = [pts[b]!, pts[a]!];
              [route[a - fixed], route[b - fixed]] = [route[b - fixed]!, route[a - fixed]!];
            }
            again = true;
          }
    }
    return { route, km: pathLength(pts) };
  };
  const nearest = (first: LngLat, seed: T[]) => {
    const left = stops.filter((s) => !seed.includes(s)), route = [...seed];
    for (let here = first; left.length; ) {
      let k = 0;
      for (let i = 1; i < left.length; i++) if (haversine(here, at(left[i]!)) < haversine(here, at(left[k]!))) k = i;
      const [next] = left.splice(k, 1);
      route.push(next!);
      here = at(next!);
    }
    return improve(route);
  };
  if (start) return nearest(start, []).route;
  return stops.map((s) => nearest(at(s), [s])).reduce((a, b) => (b.km < a.km ? b : a)).route;
}

/** Google Maps accepts nine waypoints between origin and destination, so longer routes become several links that join up. */
export function directionsLinks(points: LngLat[]): string[] {
  const c = (p: LngLat) => `${p[1].toFixed(6)},${p[0].toFixed(6)}`;
  const out: string[] = [];
  for (let i = 0; i < points.length - 1; i += 10) {
    const leg = points.slice(i, i + 11);
    const via = leg.slice(1, -1).map(c).join('|');
    out.push(`https://www.google.com/maps/dir/?${new URLSearchParams({ api: '1', origin: c(leg[0]!), destination: c(leg.at(-1)!), ...(via ? { waypoints: via } : {}), travelmode: 'driving' })}`);
  }
  if (points.length === 1) out.push(`https://www.google.com/maps/dir/?${new URLSearchParams({ api: '1', destination: c(points[0]!), travelmode: 'driving' })}`);
  return out;
}

export const inBbox = (p: { lng: number; lat: number }, b: Bbox) => p.lng >= b[0] && p.lng <= b[2] && p.lat >= b[1] && p.lat <= b[3];

/** Same normalisation as the stored place aliases (src/server/datasets/sync.ts). */
export const placeKey = (s: string) => s.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

export const PLACE_KIND: Record<string, string> = { region: 'State', county: 'District', locality: 'Town', macrohood: 'Area', neighborhood: 'Neighbourhood', microhood: 'Neighbourhood' };

/* ---------- API shapes ---------- */

export interface LeadPoint {
  id: string;
  name: string;
  score: number | null;
  website_status: string;
  stage: string;
  sample: boolean;
  dnc: boolean;
  cls: MarkerClass;
  lng: number;
  lat: number;
}
export interface PlaceHit {
  id: string;
  name: string;
  name_en: string | null;
  name_ms: string | null;
  name_zh: string | null;
  subtype: string;
  state: string | null;
  lng: number;
  lat: number;
  bbox: Bbox | null;
}
/** The part of the map being worked on: a rectangle, or a state, district or town by its boundary. */
export type AreaShape = { type: 'bbox'; bbox: Bbox } | { type: 'place'; id: string; name: string; bbox: Bbox };
export interface OpenListing {
  id: string;
  name: string;
  category: string | null;
  presence: Presence;
  lng: number;
  lat: number;
  lead_id: string | null;
}
export interface AreaSummary {
  leads: { total: number; items: LeadPoint[]; classes: Record<MarkerClass, number> };
  listings: { total: number; presence: Record<Presence, number>; saved: number; items: OpenListing[] };
}
