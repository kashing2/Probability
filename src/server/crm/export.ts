import { toCsv } from '@/lib/csv';
import { klDay } from '@/lib/dates';
import { stateName } from '@/lib/format';
import { stageById, WEBSITE_STATUS, type StageId, type WebsiteStatus } from '@/lib/stages';
import { industryById } from '@/lib/taxonomy';
import { audit } from '../audit';
import { businessWhere, type BusinessFilters } from '../businesses';
import type { Scope, Tx } from '../db';

/** Providers whose terms do not allow their content to leave the application. */
const NO_EXPORT = ['google_places'];
export const MAX_EXPORT = 50_000;

const HEADER = ['Business name', 'Trading name', 'Industry', 'Website', 'Website status', 'Phone', 'WhatsApp', 'Email', 'Social profiles', 'Address', 'Postcode', 'City', 'State', 'Latitude', 'Longitude',
  'Opportunity score', 'Evidence confidence', 'Stage', 'Lost reason', 'Do not contact', 'Assigned to', 'Tags', 'Open deal value (MYR)', 'Next follow-up', 'Last contact', 'Added on', 'Sample data', 'Sources', 'Source links', 'Licences', 'Attribution'];

/** The same rows as the table, minus records that a source does not allow us to export. Returns how many those were. */
export async function exportBusinesses(sql: Tx, scope: Scope, f: BusinessFilters): Promise<{ csv: string; rows: number; omitted: number; truncated: boolean }> {
  const where = businessWhere(sql, f, scope);
  const blocked = sql`exists (select 1 from business_sources s where s.business_id = b.id and s.provider = any(${NO_EXPORT}))`;
  const [c] = await sql`select count(*)::int as n from businesses b where ${where} and ${blocked}`;
  const rows = await sql`
    select b.name, b.trading_name, b.industry, b.website_url, b.website_status, b.phone, b.whatsapp_url, b.email, b.socials, b.address, b.postcode, b.city, b.state, st_y(b.geom) as lat, st_x(b.geom) as lng,
      b.opportunity_score, b.score_confidence, b.stage, b.lost_reason, b.do_not_contact, u.name as assignee, b.tags, b.discovered_at, b.is_sample,
      (select coalesce(sum(d.value), 0)::float8 from deals d where d.business_id = b.id and d.status = 'open') as open_value,
      (select min(x.due_at) from follow_ups x where x.business_id = b.id and x.done_at is null) as next_follow_up,
      (select max(a.at) from activities a where a.business_id = b.id and a.direction is not null) as last_contact_at, s.providers, s.links, s.licences, s.attribution
    from businesses b left join users u on u.id = b.assigned_to
      left join lateral (select string_agg(distinct provider, '; ') as providers, string_agg(distinct source_url, '; ') as links, string_agg(distinct license, '; ') as licences, string_agg(distinct attribution, '; ') as attribution
        from business_sources where business_id = b.id) s on true
    where ${where} and not ${blocked} order by b.opportunity_score desc nulls last, b.id limit ${MAX_EXPORT + 1}`;
  const truncated = rows.length > MAX_EXPORT;
  const day = (d: Date | null) => (d ? klDay(d) : '');
  const csv = toCsv(HEADER, rows.slice(0, MAX_EXPORT).map((r) => [
    r.name, r.trading_name, (r.industry && industryById.get(r.industry)?.label.en) ?? r.industry, r.website_url, WEBSITE_STATUS[r.website_status as WebsiteStatus].label, r.phone, r.whatsapp_url, r.email,
    (r.socials as { url: string }[]).map((s) => s.url).join('; '), r.address, r.postcode, r.city, stateName(r.state), r.lat, r.lng, r.opportunity_score, r.score_confidence, stageById[r.stage as StageId].label, r.lost_reason,
    r.do_not_contact ? 'Yes' : 'No', r.assignee, r.tags.join(', '), r.open_value, day(r.next_follow_up), day(r.last_contact_at), day(r.discovered_at), r.is_sample ? 'Yes, invented for demonstration' : 'No', r.providers, r.links, r.licences, r.attribution
  ]));
  const n = Math.min(rows.length, MAX_EXPORT);
  await audit(sql, scope, 'leads.exported', 'export', undefined, { rows: n, omitted: c!.n, truncated, filters: f });
  return { csv, rows: n, omitted: c!.n, truncated };
}
