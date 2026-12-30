import { z } from 'zod';
import { readSettings, settingsSchema } from '@/lib/settings';
import { route } from '@/server/api';
import { audit } from '@/server/audit';
import { json, withOrg } from '@/server/db';
import { AppError, badRequest } from '@/server/errors';
import { enqueue } from '@/server/queue';

export const GET = route({ permission: 'data.read' }, async ({ session }) => ({ org: { name: session.org.name, country: session.org.country, currency: session.org.currency, timezone: session.org.timezone }, settings: readSettings(session.org.settings) }));

const shape = settingsSchema.shape;
/** Whole sections are replaced, so a section is always complete and valid. */
const body = z.object({
  name: z.string().trim().min(1).max(120).optional(),
  timezone: z.string().max(60).refine((t) => { try { new Intl.DateTimeFormat('en', { timeZone: t }); return true; } catch { return false; } }, 'Unknown time zone.').optional(),
  settings: z.object({ weights: shape.weights, territory: shape.territory, outreach: shape.outreach, ai: shape.ai, retention: shape.retention, acquisitionCostPerMonth: shape.acquisitionCostPerMonth, priceOverrides: shape.priceOverrides }).partial().optional()
});
export const PATCH = route({ permission: 'settings.write', body: z.unknown() }, async ({ scope, session, body: raw }) => {
  const sent = (raw as { settings?: object })?.settings;
  const b = body.parse(raw);
  // Parsing fills defaults in for sections that were not sent. Keep only what was.
  const given = Object.fromEntries(Object.entries(b.settings ?? {}).filter(([k]) => sent && k in sent));
  if (given.weights && !Object.values(given.weights as Record<string, number>).some((w) => w > 0)) throw badRequest('At least one factor needs a weight above 0.');
  for (const [k, p] of Object.entries((given.priceOverrides ?? {}) as Record<string, { low: number; high: number }>)) if (p.low > p.high) throw badRequest(`${k}: the lower price is above the higher one.`);
  const result = await withOrg(scope, async (sql) => {
    const [cur] = await sql`select settings from organizations where id = ${scope.orgId} for update`;
    const next = settingsSchema.safeParse({ ...(cur!.settings as object), ...given });
    if (!next.success) throw new AppError(400, 'These settings are not valid.');
    await sql`update organizations set name = coalesce(${b.name ?? null}, name), timezone = coalesce(${b.timezone ?? null}, timezone), settings = ${sql.json(json(next.data))} where id = ${scope.orgId}`;
    await audit(sql, scope, 'settings.updated', 'organization', scope.orgId, { sections: [...Object.keys(given), ...(b.name ? ['name'] : []), ...(b.timezone ? ['timezone'] : [])] });
    return next.data;
  });
  if (given.weights || given.territory || given.priceOverrides) await enqueue('rescore', {}, { orgId: scope.orgId, userId: session.userId, dedupeKey: 'rescore', priority: 5 });
  return { settings: result, rescoring: !!(given.weights || given.territory || given.priceOverrides) };
});
