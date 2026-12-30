import type { z } from 'zod';
import { matchPortfolio, type PortfolioProject } from '@/lib/portfolio';
import { audit } from '../audit';
import type { Scope, Tx } from '../db';
import { badRequest, notFound } from '../errors';
import type { portfolioBody } from './schemas';

type Body = z.output<typeof portfolioBody>;
const defined = (o: object) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));

export async function listPortfolio(sql: Tx, id?: string): Promise<PortfolioProject[]> {
  return (await sql`select p.id, p.name, p.url, p.industries, p.services, p.technology, p.description, p.case_study, p.case_study_approved, p.verified_results, p.permission, p.position, p.updated_at,
      (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'label', f.label, 'name', f.name, 'width', f.width, 'height', f.height) order by f.created_at), '[]') from files f where f.portfolio_id = p.id and f.kind = 'portfolio') as files
    from portfolio_projects p ${id ? sql`where p.id = ${id}` : sql``} order by p.position, p.created_at`) as unknown as PortfolioProject[];
}
/** Projects relevant to a business, for proposals and message drafts. */
export const portfolioFor = async (sql: Tx, industry: string | null, services: string[]) => matchPortfolio(await listPortfolio(sql), industry, services);

function check(b: Partial<Body>) {
  if (b.url && !/^https?:\/\/[^\s/]+\.[^\s]+$/i.test(b.url)) throw badRequest('Enter the full web address, starting with https://.');
  if (b.case_study_approved && !b.case_study) throw badRequest('Write the case study before approving it.');
  if (b.case_study_approved && !['granted', 'own_project'].includes(b.permission ?? '')) throw badRequest('A case study can be approved once the client has agreed that the project may be shown.');
}

export async function createProject(sql: Tx, scope: Scope, b: Body): Promise<string> {
  check(b);
  const [r] = await sql`insert into portfolio_projects ${sql({ ...defined(b), org_id: scope.orgId } as never)} returning id`;
  await audit(sql, scope, 'portfolio.created', 'portfolio', r!.id, { name: b.name, permission: b.permission });
  return r!.id;
}
export async function updateProject(sql: Tx, scope: Scope, id: string, p: Partial<Body>) {
  const [cur] = await sql`select * from portfolio_projects where id = ${id} for update`;
  if (!cur) throw notFound('Project');
  const next = { ...cur, ...p } as Body;
  // Withdrawing permission withdraws the case study with it.
  if (p.permission && !['granted', 'own_project'].includes(p.permission) && p.case_study_approved === undefined) next.case_study_approved = p.case_study_approved = false;
  check(next);
  const set = defined(p);
  if (!Object.keys(set).length) return;
  await sql`update portfolio_projects set ${sql(set as never)} where id = ${id}`;
  await audit(sql, scope, 'portfolio.updated', 'portfolio', id, { fields: Object.keys(set), permission: next.permission, case_study_approved: next.case_study_approved });
}
/** Returns the storage keys of its screenshots, to remove after the transaction commits. */
export async function deleteProject(sql: Tx, scope: Scope, id: string): Promise<string[]> {
  const files = await sql`select storage_key from files where portfolio_id = ${id}`;
  const [p] = await sql`delete from portfolio_projects where id = ${id} returning name`;
  if (!p) throw notFound('Project');
  await audit(sql, scope, 'portfolio.deleted', 'portfolio', id, { name: p.name });
  return files.map((f) => f.storage_key as string);
}
