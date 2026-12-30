import type { PlaceRef } from '@/lib/query';
import { system } from '../db';

const RANK = `case subtype when 'region' then 0 when 'county' then 1 when 'locality' then 1 when 'macrohood' then 3 when 'neighborhood' then 4 else 5 end`;

/** Finds the best place named in a list of candidate phrases. Longer names win, then larger places. */
export async function resolvePlace(candidates: string[], country: string): Promise<(PlaceRef & { matched: string }) | null> {
  if (!candidates.length) return null;
  const rows = await system`
    select id, name, subtype, state, population, geom is not null as area, (select a from unnest(aliases) a where a = any(${candidates}) order by length(a) desc limit 1) as matched
    from geo_divisions where country = ${country} and subtype <> 'country' and aliases && ${candidates}
    order by length((select a from unnest(aliases) a where a = any(${candidates}) order by length(a) desc limit 1)) desc, ${system.unsafe(RANK)}, population desc nulls last, area desc limit 1`;
  const r = rows[0];
  return r ? { id: r.id, name: r.name, subtype: r.subtype, state: r.state, matched: r.matched } : null;
}

export async function placeById(id: string): Promise<PlaceRef | null> {
  const [r] = await system`select id, name, subtype, state from geo_divisions where id = ${id}`;
  return (r as unknown as PlaceRef) ?? null;
}

/** Type-ahead for place pickers. */
export async function suggestPlaces(q: string, country: string) {
  const n = q.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
  if (n.length < 2 && !/[\u3400-\u9fff]/.test(n)) return [];
  return system`select id, name, subtype, state, st_x(center) as lng, st_y(center) as lat from geo_divisions
    where country = ${country} and subtype <> 'country' and exists (select 1 from unnest(aliases) a where a like ${`${n.replace(/[%_\\]/g, '')}%`})
    order by ${system.unsafe(RANK)}, population desc nulls last, length(name) limit 8`;
}
