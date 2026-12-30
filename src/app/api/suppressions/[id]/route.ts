import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { withOrg } from '@/server/db';

/** Managers and above only: taking someone off the list means they can be contacted again. */
export const DELETE = route({ permission: 'leads.delete' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const [s] = await sql`delete from suppressions where id = ${params.id!} returning kind`;
    await audit(sql, scope, 'suppression.removed', 'suppression', params.id, { kind: s?.kind });
  })
);
