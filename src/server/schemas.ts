import { z } from 'zod';
import { STAGE_IDS } from '@/lib/stages';

const csv = z.string().transform((s) => s.split(',').map((x) => x.trim()).filter(Boolean)).optional();
const int = (max: number) => z.coerce.number().int().min(0).max(max).optional();

/** Query string accepted by every list, map and export of businesses. */
export const businessQuery = z.object({
  q: z.string().max(200).optional(), industry: csv, state: csv, stage: csv, website_status: csv, source: csv, tag: csv,
  min_score: int(100), max_score: int(100),
  assigned: z.string().regex(/^(me|none|[0-9a-f-]{36})$/).optional(),
  bbox: z.string().transform((s, c) => {
    const v = s.split(',').map(Number);
    if (v.length !== 4 || v.some((n) => !Number.isFinite(n))) c.addIssue({ code: 'custom', message: 'bbox must be west,south,east,north' });
    return v as [number, number, number, number];
  }).optional(),
  has: csv.transform((v) => v as ('phone' | 'email' | 'website' | 'follow_up')[] | undefined),
  sort: z.enum(['score', 'recent', 'name', 'stage', 'updated', 'value', 'follow_up', 'contact']).optional(), dir: z.enum(['asc', 'desc']).optional(),
  limit: int(1000), offset: int(1_000_000)
});

const text = (n: number) => z.string().trim().max(n).nullish().transform((v) => (v === undefined ? undefined : v || null));
export const businessBody = z.object({
  name: z.string().trim().min(1, 'Enter a business name.').max(300), trading_name: text(300), industry: text(40), category: text(80), state: text(10), city: text(120), district: text(120),
  postcode: text(12), address: text(500), lat: z.number().min(-90).max(90).nullish(), lng: z.number().min(-180).max(180).nullish(), website_url: text(500), email: text(254), phone: text(40),
  whatsapp_url: text(300), socials: z.array(z.string().max(500)).max(12).optional(), opening_hours: text(300), rating: z.number().min(0).max(5).nullish(), review_count: z.number().int().min(0).nullish(),
  tags: z.array(z.string().trim().min(1).max(40)).max(30).optional()
});
export const businessPatch = businessBody.partial().extend({
  assigned_to: z.uuid().nullish(),
  website_status: z.enum(['verified', 'not_found', 'unavailable', 'inaccessible', 'unknown']).optional()
});
export const stageBody = z.object({ stage: z.enum(STAGE_IDS), lost_reason: z.string().trim().max(200).nullish(), position: z.number().optional(), clear_contacts: z.boolean().optional() });
