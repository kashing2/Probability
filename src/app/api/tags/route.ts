import { route } from '@/server/api';
import { withOrg } from '@/server/db';

/** Tags and sources in use, with counts, for filters and suggestions. */
export const GET = route({ permission: 'data.read' }, ({ scope }) =>
  withOrg(scope, async (sql) => ({
    items: await sql`select t as tag, count(*)::int as count from businesses b, unnest(b.tags) t where b.merged_into is null group by t order by count desc, t limit 500`,
    sources: await sql`select acquisition_source as source, count(*)::int as count from businesses where merged_into is null group by 1 order by count desc`
  }))
);
