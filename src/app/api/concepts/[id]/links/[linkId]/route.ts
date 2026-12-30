import { route } from '@/server/api';
import { revokeLink } from '@/server/concepts/links';
import { withOrg } from '@/server/db';

export const DELETE = route({ permission: 'concepts.share' }, ({ scope, params }) => withOrg(scope, (sql) => revokeLink(sql, scope, params.id!, params.linkId!)));
