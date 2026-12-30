import { route } from '@/server/api';
import { attach, listFiles, readUpload } from '@/server/crm/files';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, async (sql) => ({ items: await listFiles(sql, params.id!) })));
export const POST = route({ permission: 'leads.write', limit: 60 }, async ({ req, scope, params }) => {
  const f = await readUpload(req);
  return withOrg(scope, async (sql) => ({ id: await attach(sql, scope, { businessId: params.id! }, f.name, f.data) }));
});
