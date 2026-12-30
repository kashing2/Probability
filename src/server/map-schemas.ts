import { z } from 'zod';
import type { Presence } from '@/lib/geo';
import { industryById } from '@/lib/taxonomy';
import { businessQuery } from './schemas';

const list = <T extends string>(ok: (v: string) => boolean, message: string) =>
  z.string().max(1000).transform((s, c) => {
    const v = s.split(',').map((x) => x.trim()).filter(Boolean);
    if (!v.every(ok)) c.addIssue({ code: 'custom', message });
    return v as T[];
  }).optional();

/** Filters on open listings. Named apart from the lead filters, because one request can carry both. */
export const listingFilter = z.object({
  listing_industry: list((v) => industryById.has(v), 'Unknown industry.'),
  presence: list<Presence>((v) => ['website', 'social_only', 'none'].includes(v), 'Presence must be website, social_only or none.')
});

const lng = z.number().min(-180).max(180), lat = z.number().min(-90).max(90);
const bbox = z.tuple([lng, lat, lng, lat]).refine((b) => b[0] < b[2] && b[1] < b[3], 'The area is empty.');
export const areaQuery = businessQuery.extend(listingFilter.shape).extend({ place: z.string().max(100).optional() })
  .refine((q) => !!q.place !== !!q.bbox, 'Choose either a place or a rectangle.');

export const territoryBody = z.object({
  name: z.string().trim().min(1, 'Give the territory a name.').max(120),
  criteria: z.object({
    area: z.discriminatedUnion('type', [z.object({ type: z.literal('bbox'), bbox }), z.object({ type: z.literal('place'), id: z.string().max(100), name: z.string().max(200), bbox })]),
    /** The filters in use when it was saved, as the page's own query parameters. */
    filters: z.record(z.string().max(40), z.string().max(1000)).default({}),
    layers: z.object({ leads: z.boolean(), listings: z.boolean() }).default({ leads: true, listings: false })
  })
});

export const visitsBody = z.object({
  /** Calendar day and clock time in the organisation's time zone. */
  date: z.iso.date('Choose a date.'),
  start: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Enter the time of the first visit.'),
  /** Minutes from one visit to the next, travel included. */
  every: z.number().int().min(15).max(480),
  ids: z.array(z.uuid()).min(1, 'Add at least one stop.').max(40)
});
