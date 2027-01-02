import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { getTr } from '@/server/locale';
import { scheduleVisits } from '@/server/map';
import { visitsBody } from '@/server/map-schemas';

export const POST = route({ permission: 'leads.write', body: visitsBody, limit: 30 }, async ({ scope, body }) => {
  const tr = await getTr();
  return withOrg(scope, (sql) => scheduleVisits(sql, scope, body, (name) => tr('Visit {0}', name)));
});
