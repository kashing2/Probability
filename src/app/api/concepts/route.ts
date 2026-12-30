import { route } from '@/server/api';
import { createBody, listQuery } from '@/server/concepts/bodies';
import { createConcept, listConcepts } from '@/server/concepts/service';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read', query: listQuery }, ({ scope, query }) => withOrg(scope, (sql) => listConcepts(sql, query)));
export const POST = route({ permission: 'leads.write', body: createBody, limit: 30 }, ({ scope, body }) => createConcept(scope, body));
