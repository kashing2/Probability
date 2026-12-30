import { z } from 'zod';
import { route } from '@/server/api';
import { searchPlaces } from '@/server/map';

export const GET = route({ permission: 'data.read', query: z.object({ q: z.string().max(120), limit: z.coerce.number().int().min(1).max(20).default(8) }) }, async ({ query }) => ({ items: await searchPlaces(query.q, query.limit) }));
