import { route } from '@/server/api';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope }) =>
  withOrg(scope, async (sql) => ({ items: await sql`select r.id, r.day, r.content, r.created_at, s.name as schedule from daily_reports r left join schedules s on s.id = r.schedule_id order by r.created_at desc limit 30` }))
);
