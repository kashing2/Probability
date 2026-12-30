import { route } from '@/server/api';
import { createProject, listPortfolio } from '@/server/crm/portfolio';
import { portfolioBody } from '@/server/crm/schemas';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read' }, ({ scope }) => withOrg(scope, async (sql) => ({ items: await listPortfolio(sql) })));
export const POST = route({ permission: 'portfolio.write', body: portfolioBody }, ({ scope, body }) => withOrg(scope, async (sql) => (await listPortfolio(sql, await createProject(sql, scope, body)))[0]));
