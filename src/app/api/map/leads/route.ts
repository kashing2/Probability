import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { mapLeads } from '@/server/map';
import { businessQuery } from '@/server/schemas';

export const GET = route({ permission: 'data.read', query: businessQuery }, ({ scope, query }) => withOrg(scope, (sql) => mapLeads(sql, scope, query)));
