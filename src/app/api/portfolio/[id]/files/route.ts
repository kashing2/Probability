import { route } from '@/server/api';
import { attach, readUpload } from '@/server/crm/files';
import { withOrg } from '@/server/db';

export const POST = route({ permission: 'portfolio.write', limit: 60 }, async ({ req, scope, params }) => {
  const f = await readUpload(req);
  const label = f.form.get('label');
  return withOrg(scope, async (sql) => ({ id: await attach(sql, scope, { portfolioId: params.id! }, f.name, f.data, typeof label === 'string' && label ? label.slice(0, 60) : undefined) }));
});
