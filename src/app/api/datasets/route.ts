import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { system, withOrg } from '@/server/db';
import { providerList } from '@/server/discovery';
import { AppError } from '@/server/errors';
import { enqueue } from '@/server/queue';

export const GET = route({ permission: 'data.read' }, async () => {
  const [syncs, [job], providers] = await Promise.all([
    system`select distinct on (dataset, country) dataset, country, release, status, rows, error, started_at, finished_at from dataset_syncs order by dataset, country, id desc`,
    system`select id, status, progress, error, created_at from jobs where kind = 'dataset_sync' order by created_at desc limit 1`,
    providerList()
  ]);
  return { syncs, job: job ?? null, providers };
});

/** Listings are shared by every workspace of this installation, so refreshes are limited to one a day. */
export const POST = route({ permission: 'settings.write', limit: 5 }, async ({ scope, session }) => {
  const [recent] = await system`select 1 from dataset_syncs where status = 'succeeded' and finished_at > now() - interval '20 hours' limit 1`;
  if (recent) throw new AppError(409, 'The listings were updated less than a day ago. New data is published about once a month.');
  await withOrg(scope, (sql) => audit(sql, scope, 'dataset.sync_requested'));
  return { jobId: await enqueue('dataset_sync', { country: session.org.country }, { orgId: null, userId: scope.userId, dedupeKey: `sync:${session.org.country}`, maxAttempts: 2 }) };
});
