import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { scheduleVisits } from '@/server/map';
import { visitsBody } from '@/server/map-schemas';

export const POST = route({ permission: 'leads.write', body: visitsBody, limit: 30 }, ({ scope, body }) => withOrg(scope, (sql) => scheduleVisits(sql, scope, body)));
