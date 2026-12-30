import { route } from '@/server/api';
import { linkBody } from '@/server/concepts/bodies';
import { createLink, listLinks } from '@/server/concepts/links';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, async (sql) => ({ items: await listLinks(sql, params.id!) })));
export const POST = route({ permission: 'concepts.share', body: linkBody, limit: 30 }, ({ scope, params, body }) => withOrg(scope, (sql) => createLink(sql, scope, params.id!, body)));
