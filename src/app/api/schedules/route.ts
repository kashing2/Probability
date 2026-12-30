import { route } from '@/server/api';
import { createSchedule, listSchedules, scheduleBody } from '@/server/automation';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope }) => withOrg(scope, async (sql) => ({ items: await listSchedules(sql) })));
export const POST = route({ permission: 'automation.write', body: scheduleBody }, ({ scope, session, body }) => withOrg(scope, (sql) => createSchedule(sql, scope, body, session.org.timezone)));
