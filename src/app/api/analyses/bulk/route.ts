import { z } from 'zod';
import { queueAnalysis } from '@/server/analyzer/queue';
import { route } from '@/server/api';
import { AppError } from '@/server/errors';

const body = z.object({ businessIds: z.array(z.uuid()).min(1, 'Choose at least one business.').max(50, 'Choose at most 50 businesses at a time.') });

/** Queues up to 50 analyses behind single requests. Each site is still visited once, at the worker's own pace. */
export const POST = route({ permission: 'leads.write', body, limit: 10 }, async ({ scope, body: b }) => {
  const out = { queued: 0, already: 0, missing: 0 };
  for (const id of new Set(b.businessIds))
    try {
      out[(await queueAnalysis(scope, id, { priority: 0 })).created ? 'queued' : 'already']++;
    } catch (e) {
      if (!(e instanceof AppError && e.status === 404)) throw e;
      out.missing++;
    }
  return out;
});
