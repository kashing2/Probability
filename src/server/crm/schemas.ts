import { z } from 'zod';
import { SERVICE_IDS } from '@/lib/catalogue';
import { PERMISSIONS } from '@/lib/portfolio';
import { STAGE_IDS } from '@/lib/stages';
import { INDUSTRIES, type ServiceId } from '@/lib/taxonomy';

/** Optional text. An empty string clears the field. */
const opt = (n: number) => z.string().trim().max(n).transform((v) => v || null).nullish();
const ids = z.array(z.uuid()).min(1, 'Select at least one lead.').max(500, 'Select up to 500 leads at a time.').transform((v) => [...new Set(v)]);
const tags = z.array(z.string().trim().min(1).max(40)).min(1, 'Enter at least one tag.').max(30);
const day = z.iso.date();
const instant = z.iso.datetime({ offset: true });
const money = z.number().min(0).max(100_000_000);
const service = z.enum(SERVICE_IDS as [ServiceId, ...ServiceId[]]);

export const bulkBody = z.discriminatedUnion('action', [
  z.object({ ids, action: z.literal('assign'), assigned_to: z.uuid().nullable() }),
  z.object({ ids, action: z.literal('add_tags'), tags }),
  z.object({ ids, action: z.literal('remove_tags'), tags }),
  z.object({ ids, action: z.literal('stage'), stage: z.enum(STAGE_IDS), lost_reason: z.string().trim().max(200).nullish() }),
  z.object({ ids, action: z.literal('rescore') }),
  z.object({ ids, action: z.literal('delete') })
]);

export const ACTIVITY_TYPES = ['note', 'call', 'whatsapp', 'email', 'instagram', 'facebook', 'meeting', 'visit'] as const;
export const activityBody = z
  .object({ type: z.enum(ACTIVITY_TYPES), direction: z.enum(['in', 'out']).nullish(), outcome: opt(120), body: opt(5000), at: instant.optional() })
  .refine((a) => a.type === 'note' || a.direction, { path: ['direction'], message: 'Say whether you contacted them or they contacted you.' })
  .refine((a) => a.type !== 'note' || a.body, { path: ['body'], message: 'Write something first.' });

export const dealBody = z.object({ title: z.string().trim().min(1, 'Enter a title.').max(200), service: service.nullish(), value: money, expected_close: day.nullish(), owner_id: z.uuid().nullish() });
export const dealPatch = dealBody.partial().extend({ status: z.enum(['open', 'won', 'lost']).optional(), lost_reason: opt(200) });
export const wonBody = z.object({ deals: z.array(z.object({ id: z.uuid(), value: money })).max(50).default([]), new_deal: dealBody.pick({ title: true, service: true, value: true }).nullish(), position: z.number().optional() });

export const FOLLOW_UP_KINDS = ['call', 'whatsapp', 'email', 'meeting', 'visit', 'task'] as const;
const followUp = z.object({ kind: z.enum(FOLLOW_UP_KINDS), title: z.string().trim().min(1, 'Say what needs to be done.').max(200), due_at: instant, assigned_to: z.uuid().nullish() });
export const followUpBody = followUp.extend({ business_id: z.uuid() });
export const followUpPatch = followUp.partial().extend({
  done: z.boolean().optional(),
  outcome: opt(500),
  /** Also record the contact on the timeline. */
  log: z.boolean().default(false),
  note: opt(5000),
  next: followUp.nullish()
});
const flag = z.enum(['true', 'false']).transform((v) => v === 'true').optional();
export const followUpQuery = z.object({
  from: instant.optional(), to: instant.optional(), overdue: flag, done: flag, business_id: z.uuid().optional(),
  assigned: z.string().regex(/^(me|none|[0-9a-f-]{36})$/).optional(), limit: z.coerce.number().int().min(1).max(1000).optional()
});

/** No defaults here: a default inside a partial schema would silently reset fields that a PATCH leaves out. */
const project = z.object({
  name: z.string().trim().min(1, 'Enter a project name.').max(200),
  url: opt(500),
  industries: z.array(z.enum(INDUSTRIES.map((i) => i.id) as [string, ...string[]])).max(40),
  services: z.array(service).max(9),
  technology: z.array(z.string().trim().min(1).max(60)).max(30),
  description: z.string().trim().max(3000),
  case_study: opt(20_000), case_study_approved: z.boolean(), verified_results: opt(3000),
  permission: z.enum(Object.keys(PERMISSIONS) as [keyof typeof PERMISSIONS, ...(keyof typeof PERMISSIONS)[]]),
  position: z.number().int().min(0).max(10_000)
});
export const portfolioPatch = project.partial();
export const portfolioBody = portfolioPatch.required({ name: true });

const VIEW_KEYS = ['q', 'industry', 'state', 'stage', 'website_status', 'source', 'tag', 'min_score', 'max_score', 'assigned', 'has', 'sort', 'dir'] as const;
export const viewBody = z.object({ name: z.string().trim().min(1, 'Name this view.').max(80), criteria: z.partialRecord(z.enum(VIEW_KEYS), z.string().max(500)) });
export const duplicateBody = z.object({ a_id: z.uuid(), b_id: z.uuid(), action: z.enum(['merge', 'branch', 'distinct']), keep_id: z.uuid().optional() });
