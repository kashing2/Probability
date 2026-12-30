import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { buildBrief } from '@/server/concepts/factory';
import { withOrg } from '@/server/db';

export const GET = route({ permission: 'data.read', limit: 60 }, ({ scope, params }) =>
  withOrg(scope, async (sql) => {
    const brief = await buildBrief(sql, scope, params.id!);
    await audit(sql, scope, 'concept.brief_downloaded', 'concept', params.id!);
    const name = `build-brief-${brief.business.name.replace(/[^\p{L}\p{N}]+/gu, '-').slice(0, 60).replace(/^-|-$/g, '')}.json`;
    return new Response(JSON.stringify(brief, null, 2), { headers: { 'content-type': 'application/json; charset=utf-8', 'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(name)}`, 'cache-control': 'private, no-store' } });
  })
);
