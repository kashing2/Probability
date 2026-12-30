import { analytics, analyticsQuery } from '@/server/analytics';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read', query: analyticsQuery }, ({ scope, query }) => withOrg(scope, (sql) => analytics(sql, scope, query)));
