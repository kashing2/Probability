import { z } from 'zod';
import { route } from '@/server/api';
import { saveListings } from '@/server/discovery';

const body = z.object({ provider: z.string().max(40).default('overture'), ids: z.array(z.string().min(1).max(300)).min(1, 'Select at least one business.').max(200) });
export const POST = route({ permission: 'leads.write', body, limit: 30 }, ({ scope, body }) => saveListings(scope, body.provider, [...new Set(body.ids)]));
