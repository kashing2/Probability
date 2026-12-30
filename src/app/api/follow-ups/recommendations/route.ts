import { z } from 'zod';
import { route } from '@/server/api';
import { recommendations } from '@/server/crm/follow-ups';
import { withOrg } from '@/server/db';

const query = z.object({ assigned: z.string().regex(/^(me|none|[0-9a-f-]{36})$/).optional(), limit: z.coerce.number().int().min(1).max(50).optional() });

export const GET = route({ permission: 'data.read', query }, ({ scope, query }) => withOrg(scope, async (sql) => ({ items: await recommendations(sql, scope, query) })));
