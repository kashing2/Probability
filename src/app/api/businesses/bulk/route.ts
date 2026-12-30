import { can } from '@/lib/permissions';
import { route } from '@/server/api';
import { bulkUpdate } from '@/server/crm/bulk';
import { bulkBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';
import { forbidden } from '@/server/errors';
import { storage } from '@/server/storage';

export const POST = route({ permission: 'leads.write', body: bulkBody, limit: 60 }, async ({ scope, session, body }) => {
  if (body.action === 'delete' && !can(session.role, 'leads.delete')) throw forbidden();
  const { files, ...result } = await withOrg(scope, (sql) => bulkUpdate(sql, scope, body));
  await Promise.all(files.map((k) => storage.delete(k)));
  return result;
});
