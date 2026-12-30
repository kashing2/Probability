import { route } from '@/server/api';
import { baseTile, tileId, tileResponse } from '@/server/map';

export const GET = route({ permission: 'data.read', limit: 3000 }, async ({ params }) => tileResponse(await baseTile(tileId(params, 14))));
