import { z } from 'zod';
import { route } from '@/server/api';
import { criteriaSchema, discover, understand } from '@/server/discovery';

const body = z.object({
  /** Free text. Ignored when criteria are sent, which happens once a person edits what was understood. */
  text: z.string().trim().max(300).optional(),
  criteria: criteriaSchema.optional(),
  provider: z.string().max(40).default('overture'),
  offset: z.number().int().min(0).max(5000).default(0)
}).refine((b) => b.text || b.criteria, { message: 'Type what you are looking for.' });

export const POST = route({ permission: 'data.read', body, limit: 60 }, async ({ scope, body, session }) => {
  const u = body.criteria ? { criteria: body.criteria, language: 'en', engine: 'rules' as const } : await understand(body.text!, session.org.country, scope);
  return { language: u.language, engine: u.engine, ...(await discover(scope, body.provider, u.criteria, { limit: 50, offset: body.offset })) };
});
