import { can } from '@/lib/permissions';
import { route } from '@/server/api';
import { removeFile } from '@/server/crm/files';
import { withOrg } from '@/server/db';
import { storage } from '@/server/storage';

/** Attachments and portfolio screenshots. Generated screenshots and exports belong to their analysis or concept. */
export const DELETE = route({ permission: 'leads.write' }, async ({ scope, session, params }) => {
  const key = await withOrg(scope, (sql) => removeFile(sql, scope, params.id!, (kind) => can(session.role, kind === 'portfolio' ? 'portfolio.write' : 'leads.write')));
  await storage.delete(key);
});
