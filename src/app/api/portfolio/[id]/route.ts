import { route } from '@/server/api';
import { deleteProject, listPortfolio, updateProject } from '@/server/crm/portfolio';
import { portfolioPatch } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';
import { storage } from '@/server/storage';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const [p] = await listPortfolio(sql, params.id!);
    if (!p) throw notFound('Project');
    return p;
  })
);
export const PATCH = route({ permission: 'portfolio.write', body: portfolioPatch }, ({ scope, params, body }) =>
  withOrg(scope, async (sql) => {
    await updateProject(sql, scope, params.id!, body);
    return (await listPortfolio(sql, params.id!))[0];
  })
);
export const DELETE = route({ permission: 'portfolio.write' }, async ({ scope, params }) => {
  const keys = await withOrg(scope, (sql) => deleteProject(sql, scope, params.id!));
  await Promise.all(keys.map((k) => storage.delete(k)));
});
