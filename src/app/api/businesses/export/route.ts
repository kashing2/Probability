import { klDay } from '@/lib/dates';
import { route } from '@/server/api';
import { exportBusinesses } from '@/server/crm/export';
import { withOrg } from '@/server/db';
import { businessQuery } from '@/server/schemas';

export const GET = route({ permission: 'leads.export', query: businessQuery, limit: 20 }, async ({ scope, query }) => {
  const r = await withOrg(scope, (sql) => exportBusinesses(sql, scope, query));
  return new Response(r.csv, {
    headers: {
      'content-type': 'text/csv; charset=utf-8',
      'content-disposition': `attachment; filename="kode-scout-leads-${klDay()}.csv"`,
      'cache-control': 'no-store',
      'x-rows': String(r.rows),
      'x-omitted': String(r.omitted),
      'x-truncated': String(r.truncated)
    }
  });
});
