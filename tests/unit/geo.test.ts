import { describe, expect, it } from 'vitest';
import { directionsLinks, haversine, markerClass, MARKERS, orderStops, pathLength, type LngLat } from '@/lib/geo';

describe('marker class', () => {
  const m = (score: number | null, website_status = 'unknown', digital_maturity: number | null = null) => markerClass({ score, website_status, digital_maturity });
  it('follows the score at its limits', () => {
    expect([m(70), m(69), m(50), m(49), m(null)]).toEqual(['high', 'moderate', 'moderate', 'unclear', 'unclear']);
  });
  it('calls a presence strong only when the website was verified', () => {
    expect(m(30, 'verified')).toBe('strong');
    expect(m(60, 'verified', 70)).toBe('strong');
    expect(m(60, 'verified', 69)).toBe('moderate');
    expect(m(60, 'unavailable', 95)).toBe('moderate');
    expect(m(30, 'unavailable')).toBe('unclear');
    expect(m(null, 'verified')).toBe('unclear');
  });
  it('never hides a high-priority opportunity behind a good website', () => expect(m(80, 'verified', 90)).toBe('high'));
  it('gives every class its own shape, so colour is not the only cue', () => expect(new Set(Object.values(MARKERS).map((x) => x.shape)).size).toBe(4));
});

describe('visit order', () => {
  const at = (lng: number, lat = 4.6) => ({ lng, lat });
  const points = (s: { lng: number; lat: number }[]) => s.map((p): LngLat => [p.lng, p.lat]);
  it('measures straight-line distance', () => {
    expect(haversine([101.0901, 4.5975], [101.6869, 3.139])).toBeCloseTo(175, -1); // Ipoh to Kuala Lumpur
    expect(pathLength([])).toBe(0);
  });
  it('walks along a line whatever order the stops were picked in, starting near the start', () => {
    const line = [101.3, 101.1, 101.5, 101.2, 101.4].map((x) => at(x));
    expect(orderStops(line, [101, 4.6]).map((s) => s.lng)).toEqual([101.1, 101.2, 101.3, 101.4, 101.5]);
    expect(orderStops(line, [101.6, 4.6]).map((s) => s.lng)).toEqual([101.5, 101.4, 101.3, 101.2, 101.1]);
  });
  it('never makes a route longer, loses a stop or changes the input', () => {
    let seed = 11;
    const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
    for (let k = 0; k < 25; k++) {
      const stops = Array.from({ length: 12 }, (_, id) => ({ id, ...at(101 + rnd() / 10, 4.5 + rnd() / 10) }));
      const before = structuredClone(stops), r = orderStops(stops);
      expect(pathLength(points(r))).toBeLessThanOrEqual(pathLength(points(stops)) + 1e-9);
      expect(r.map((s) => s.id).sort((a, b) => a - b)).toEqual(stops.map((s) => s.id));
      expect(stops).toEqual(before);
    }
  });
  it('splits Google Maps links at nine stops on the way and joins the parts', () => {
    const links = directionsLinks(Array.from({ length: 25 }, (_, i): LngLat => [101 + i / 100, 4.6])).map((l) => new URL(l).searchParams);
    expect(links).toHaveLength(3);
    for (const p of links) expect((p.get('waypoints') ?? '').split('|').length).toBeLessThanOrEqual(9);
    expect(links[1]!.get('origin')).toBe(links[0]!.get('destination'));
    expect(links[2]!.get('origin')).toBe(links[1]!.get('destination'));
    expect(links[0]!.get('origin')).toMatch(/^4\.6\d*,101\.0+$/); // latitude first
    expect(directionsLinks([[101, 4.6]])).toHaveLength(1);
  });
});
