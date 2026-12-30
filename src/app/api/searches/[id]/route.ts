import { route } from '@/server/api';
import { withOrg } from '@/server/db';

export const DELETE = route({ permission: 'leads.write' }, ({ scope, params }) => withOrg(scope, async (sql) => { await sql`delete from saved_searches where id = ${params.id!} and kind = 'search'`; }));
