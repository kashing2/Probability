import { route } from '@/server/api';
import { runSchedule } from '@/server/automation';

export const POST = route({ permission: 'automation.write', limit: 10 }, ({ scope, params }) => runSchedule(scope, params.id!));
