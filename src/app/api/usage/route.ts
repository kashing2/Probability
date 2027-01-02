import { readSettings } from '@/lib/settings';
import { aiStatus } from '@/server/ai/gateway';
import { searchesThisMonth } from '@/server/analyzer/web-search';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { env } from '@/server/env';

export const GET = route({ permission: 'data.read' }, async ({ scope, session }) => {
  const search = { configured: !!env.tavilyKey, used: await searchesThisMonth(scope), limit: env.tavilyMonthlyLimit };
  return withOrg(scope, async (sql) => {
    const rows = await sql`select provider, operation, count(*)::int as calls, sum(cost_usd)::float8 as usd, sum((units->>'input')::int)::int as input, sum((units->>'output')::int)::int as output from usage_events where at >= date_trunc('month', now()) group by 1, 2 order by usd desc`;
    const [files] = await sql`select count(*)::int as n, coalesce(sum(size), 0)::float8 as bytes from files`;
    const s = aiStatus();
    return { ai: s.configured ? { configured: true, provider: s.provider, model: s.model } : s, budget: readSettings(session.org.settings).ai, month: rows, files, search };
  });
});
