import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { withOrg } from '@/server/db';

export const DELETE = route({ permission: 'team.write' }, ({ scope, params }) => withOrg(scope, async (sql) => { await sql`delete from invites where id = ${params.id!}`; await audit(sql, scope, 'team.invite_revoked', 'invite', params.id); }));
