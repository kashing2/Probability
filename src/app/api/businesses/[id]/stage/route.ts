import { route } from '@/server/api';
import { can } from '@/lib/permissions';
import { getBusiness, setStage } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { forbidden } from '@/server/errors';
import { stageBody } from '@/server/schemas';

export const POST = route({ permission: 'leads.write', body: stageBody }, ({ scope, session, params, body }) => {
  // The same right as removing an entry from the list in Settings.
  if (body.clear_contacts && !can(session.role, 'leads.delete')) throw forbidden();
  return withOrg(scope, async (sql) => {
    await setStage(sql, scope, params.id!, body.stage, { lostReason: body.lost_reason, position: body.position, clearContacts: body.clear_contacts });
    return getBusiness(sql, params.id!);
  });
});
