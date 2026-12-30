import { route } from '@/server/api';
import { duplicateBody } from '@/server/concepts/bodies';
import { duplicateConcept } from '@/server/concepts/service';
import { withOrg } from '@/server/db';

export const POST = route({ permission: 'leads.write', body: duplicateBody, limit: 60 }, ({ scope, params, body }) => withOrg(scope, (sql) => duplicateConcept(sql, scope, params.id!, body)));
