import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { getBusiness, updateBusiness } from '@/server/businesses';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';
import { businessPatch } from '@/server/schemas';
import { storage } from '@/server/storage';

export const GET = route({ permission: 'data.read' }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const business = await getBusiness(sql, params.id!);
    const sources = await sql`select id, provider, external_id, source_url, license, attribution, fields, retrieved_at, expires_at from business_sources where business_id = ${params.id!} order by retrieved_at`;
    const duplicates = await sql`select d.a_id, d.b_id, d.score, d.reasons, d.status, o.id, o.name, o.city, o.state from duplicate_candidates d
      join businesses o on o.id = case when d.a_id = ${params.id!} then d.b_id else d.a_id end and o.merged_into is null
      where ${params.id!} in (d.a_id, d.b_id) and d.status in ('open', 'branch')`;
    return { business, sources, duplicates };
  })
);

export const PATCH = route({ permission: 'leads.write', body: businessPatch }, ({ scope, params, body }) =>
  withOrg(scope, async (sql) => {
    await updateBusiness(sql, scope, params.id!, body);
    return getBusiness(sql, params.id!);
  })
);

/** Permanent removal of the record, its history and its stored files. */
export const DELETE = route({ permission: 'leads.delete' }, async ({ scope, params }) => {
  const keys = await withOrg(scope, async (sql) => {
    const files = await sql`select storage_key from files where business_id = ${params.id!} or analysis_id in (select id from site_analyses where business_id = ${params.id!}) or concept_id in (select id from concepts where business_id = ${params.id!})`;
    const [gone] = await sql`delete from businesses where id = ${params.id!} returning name`;
    if (!gone) throw notFound('Business');
    await audit(sql, scope, 'lead.deleted', 'business', params.id, { files: files.length });
    return files.map((f) => f.storage_key as string);
  });
  await Promise.all(keys.map((k) => storage.delete(k)));
});
