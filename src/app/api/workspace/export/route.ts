import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { withOrg } from '@/server/db';

const TABLES = ['businesses', 'business_sources', 'duplicate_candidates', 'site_analyses', 'concepts', 'analyst_reports', 'message_drafts', 'suppressions', 'deals', 'activities', 'follow_ups', 'saved_searches', 'portfolio_projects', 'imports', 'daily_reports', 'schedules', 'files', 'usage_events', 'audit_logs'] as const;

/** Everything this workspace owns, as one JSON file. Records from sources that forbid export are left out. */
export const GET = route({ permission: 'settings.write', limit: 3 }, ({ scope, session }) =>
  withOrg(scope, async (sql) => {
    await audit(sql, scope, 'workspace.exported');
    const out: Record<string, unknown> = { exported_at: new Date().toISOString(), workspace: { name: session.org.name, settings: session.org.settings } };
    for (const t of TABLES) {
      const rows = await sql`select * from ${sql(t)} ${t === 'business_sources' ? sql`where provider <> 'google_places'` : sql``}`;
      out[t] = rows.map((r) => { const { org_id: _o, storage_key: _k, ...rest } = r; return rest; });
    }
    return new Response(JSON.stringify(out), { headers: { 'content-type': 'application/json', 'content-disposition': `attachment; filename="kode-scout-export-${new Date().toISOString().slice(0, 10)}.json"`, 'cache-control': 'no-store' } });
  })
);
