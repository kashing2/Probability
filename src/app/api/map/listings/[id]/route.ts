import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { openListing } from '@/server/map';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) => withOrg(scope, (sql) => openListing(sql, params.id!)));
