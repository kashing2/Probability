import { z } from 'zod';
import { route } from '@/server/api';
import { suggestPlaces } from '@/server/discovery/places';

export const GET = route({ permission: 'data.read', query: z.object({ q: z.string().max(80) }) }, async ({ query, session }) => ({ items: await suggestPlaces(query.q, session.org.country) }));
