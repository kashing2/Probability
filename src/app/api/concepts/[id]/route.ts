import { route } from '@/server/api';
import { patchBody } from '@/server/concepts/bodies';
import { conceptDetail, deleteConcept, updateConcept } from '@/server/concepts/service';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, (sql) => conceptDetail(sql, params.id!)));
export const PATCH = route({ permission: 'leads.write', body: patchBody, limit: 600 }, ({ scope, params, body }) =>
  withOrg(scope, async (sql) => {
    await updateConcept(sql, scope, params.id!, body);
    return conceptDetail(sql, params.id!);
  })
);
export const DELETE = route({ permission: 'leads.write' }, async ({ scope, params }) => {
  await deleteConcept(scope, params.id!);
});
