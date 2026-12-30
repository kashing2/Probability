import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { scheduleBody, updateSchedule } from '@/server/automation';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';

// Defaults must not apply to a patch, or pausing a schedule would also switch parts of it back.
const patch = scheduleBody.partial().extend({ enabled: scheduleBody.shape.enabled.unwrap().optional() });
export const PATCH = route({ permission: 'automation.write', body: patch }, ({ scope, params, body }) => withOrg(scope, (sql) => updateSchedule(sql, scope, params.id!, body)));
export const DELETE = route({ permission: 'automation.write' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const [s] = await sql`delete from schedules where id = ${params.id!} returning name`;
    if (!s) throw notFound('Schedule');
    await sql`update jobs set cancel_requested = true where schedule_id is null and payload->>'scheduleId' = ${params.id!} and status = 'running'`;
    await audit(sql, scope, 'schedule.deleted', 'schedule', params.id, { name: s.name });
  })
);
