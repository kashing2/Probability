import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { areaSummary } from '@/server/map';
import { areaQuery } from '@/server/map-schemas';

export const GET = route({ permission: 'data.read', query: areaQuery, limit: 60 }, ({ scope, query: { place, bbox, listing_industry, presence, ...f } }) =>
  withOrg(scope, (sql) => areaSummary(sql, scope, place ? { id: place } : { bbox: bbox! }, f, { industry: listing_industry, presence }))
);
