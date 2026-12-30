import { route } from '@/server/api';
import { PLACES_MAX_ZOOM, placesTile, tileId, tileResponse } from '@/server/map';
import { listingFilter } from '@/server/map-schemas';

export const GET = route({ permission: 'data.read', query: listingFilter, limit: 3000 }, async ({ params, query }) =>
  tileResponse(await placesTile(tileId(params, PLACES_MAX_ZOOM), { industry: query.listing_industry, presence: query.presence }))
);
