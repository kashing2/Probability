import { orgSettings, rescore } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { requireScope, type JobHandler } from '../types';

/** Recalculates every score after the weights or territory change. */
export const rescoreAll: JobHandler = async (ctx) => {
  const scope = requireScope(ctx);
  const ids = (await withOrg(scope, (sql) => sql`select id from businesses where merged_into is null order by id`)).map((r) => r.id as string);
  for (let k = 0; k < ids.length; k += 100) {
    await ctx.progress('Updating scores', k, ids.length);
    await withOrg(scope, async (sql) => {
      const s = await orgSettings(sql, scope);
      for (const id of ids.slice(k, k + 100)) await rescore(sql, scope, id, s);
    });
  }
  return { updated: ids.length };
};
