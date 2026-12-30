import { z } from 'zod';
import { can } from '@/lib/permissions';
import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { forbidden } from '@/server/errors';
import { actOnMessage, editMessage } from '@/server/intel/messages';

const patch = z.object({ subject: z.string().trim().max(200).nullish(), body: z.string().trim().min(1, 'The message is empty.').max(6000).optional() });
export const PATCH = route({ permission: 'leads.write', body: patch }, ({ scope, params, body }) => withOrg(scope, (sql) => editMessage(sql, scope, params.id!, body)));

const action = z.object({ action: z.enum(['approve', 'sent', 'discard']) });
export const POST = route({ permission: 'leads.write', body: action }, ({ scope, session, params, body }) => {
  if (body.action === 'approve' && !can(session.role, 'messages.approve')) throw forbidden();
  return withOrg(scope, async (sql) => { await actOnMessage(sql, scope, params.id!, body.action); });
});
