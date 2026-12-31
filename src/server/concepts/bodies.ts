import { z } from 'zod';
import { DIRECTION_IDS, LANGS } from '@/lib/concepts/schema';

export const direction = z.enum(DIRECTION_IDS);
export const language = z.enum(LANGS);
export const createBody = z.object({ businessId: z.uuid(), direction: direction.optional(), language: language.default('en') });
/** Content is checked by updateConcept, which knows which field to name in the message. */
export const patchBody = z.object({ title: z.string().trim().min(1).max(200).optional(), direction: direction.optional(), language: language.optional(), content: z.unknown().optional() }).strict();
export const duplicateBody = z.object({ direction: direction.optional(), language: language.optional() });
export const linkBody = z.object({ days: z.number().int().min(1, 'Choose at least 1 day.').max(90, 'A link can last 90 days at most.').default(14), label: z.string().trim().max(80).optional() });
export const listQuery = z.object({ business: z.uuid().optional(), q: z.string().trim().max(100).optional(), limit: z.coerce.number().int().min(1).max(100).default(24), offset: z.coerce.number().int().min(0).max(100_000).default(0) });
export const trialQuery = z.object({ business: z.uuid(), direction, language: language.default('en') });
