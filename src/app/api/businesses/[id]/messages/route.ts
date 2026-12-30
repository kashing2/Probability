import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { draftMessage, listMessages, messageBody } from '@/server/intel/messages';

export const maxDuration = 120;
export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, (sql) => listMessages(sql, scope, params.id!)));
export const POST = route({ permission: 'leads.write', body: messageBody, limit: 30 }, ({ scope, session, params, body }) => draftMessage(scope, session, params.id!, body));
