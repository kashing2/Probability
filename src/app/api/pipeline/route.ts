import { z } from 'zod';
import { route } from '@/server/api';
import { pipeline } from '@/server/crm/pipeline';
import { withOrg } from '@/server/db';
import { businessQuery } from '@/server/schemas';

const query = businessQuery.omit({ sort: true, dir: true }).extend({ sort: z.enum(['manual', 'score', 'recent', 'value']).optional() });

export const GET = route({ permission: 'data.read', query }, ({ scope, query: { sort, limit, offset, ...filters } }) => withOrg(scope, async (sql) => ({ columns: await pipeline(sql, scope, filters, { sort, limit, offset }) })));
