import { route } from '@/server/api';
import { getBusiness, setStage } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { stageBody } from '@/server/schemas';

export const POST = route({ permission: 'leads.write', body: stageBody }, ({ scope, params, body }) =>
  withOrg(scope, async (sql) => {
    await setStage(sql, scope, params.id!, body.stage, { lostReason: body.lost_reason, position: body.position });
    return getBusiness(sql, params.id!);
  })
);
