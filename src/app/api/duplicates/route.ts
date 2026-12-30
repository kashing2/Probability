import { z } from 'zod';
import { route } from '@/server/api';
import { duplicateBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';
import { listDuplicates, mergeBusinesses, resolveDuplicate } from '@/server/duplicates';
import { badRequest } from '@/server/errors';

const query = z.object({ status: z.enum(['open', 'branch']).optional(), limit: z.coerce.number().int().min(1).max(100).optional(), offset: z.coerce.number().int().min(0).optional() });

export const GET = route({ permission: 'data.read', query }, ({ scope, query }) => withOrg(scope, (sql) => listDuplicates(sql, query)));

export const POST = route({ permission: 'leads.write', body: duplicateBody }, ({ scope, body }) =>
  withOrg(scope, async (sql) => {
    if (body.action !== 'merge') return resolveDuplicate(sql, scope, body.a_id, body.b_id, body.action);
    if (!body.keep_id || ![body.a_id, body.b_id].includes(body.keep_id)) throw badRequest('Choose which of the two records to keep.');
    await mergeBusinesses(sql, scope, body.keep_id, body.keep_id === body.a_id ? body.b_id : body.a_id);
    return { id: body.keep_id };
  })
);
