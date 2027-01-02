import { z } from 'zod';

export const FACTOR_DEFS = [
  { id: 'missing_website', label: 'No website found', weight: 30, help: 'Highest when a search has confirmed there is none. Partial when a source simply lists none.' },
  { id: 'mobile', label: 'Poor mobile experience', weight: 15, help: 'From the measured mobile score.' },
  { id: 'outdated', label: 'Outdated presentation', weight: 15, help: 'Old copyright year, legacy technology and design score.' },
  { id: 'conversion', label: 'Weak enquiry flow', weight: 15, help: 'Missing calls to action, contact options or forms.' },
  { id: 'booking', label: 'No online booking or ordering', weight: 10, help: 'Only for trades whose customers book or buy.' },
  { id: 'active', label: 'Signs of an active business', weight: 15, help: 'Recent source updates, public channels, reviews.' },
  { id: 'fit', label: 'Fit with our services', weight: 15, help: 'How well the trade matches what we build.' },
  { id: 'contact', label: 'Public contact channel', weight: 10, help: 'A published business phone, email or WhatsApp link.' },
  { id: 'geo', label: 'In our territory', weight: 5, help: 'States listed under Territory.' },
  { id: 'freshness', label: 'Evidence is recent', weight: 5, help: 'Falls as evidence ages past 30 days.' }
] as const;
export type FactorId = (typeof FACTOR_DEFS)[number]['id'];

const weights = Object.fromEntries(FACTOR_DEFS.map((f) => [f.id, z.number().min(0).max(100).default(f.weight)])) as Record<FactorId, z.ZodDefault<z.ZodNumber>>;

export const settingsSchema = z.object({
  weights: z.object(weights).prefault({}),
  territory: z.array(z.string()).default([]),
  outreach: z
    .object({
      /** Minimum days between two outgoing contacts to the same business. */
      minDaysBetween: z.number().int().min(0).max(90).default(7),
      /** Outgoing contacts to one business without a reply before drafts are blocked. */
      maxUnanswered: z.number().int().min(1).max(10).default(3),
      senderName: z.string().max(80).default(''),
      signature: z.string().max(400).default('')
    })
    .prefault({}),
  /** `conceptCopy` is off by default: in a side by side reading the built-in copy was better than a small model's. */
  ai: z.object({ enabled: z.boolean().default(true), conceptCopy: z.boolean().default(false), monthlyBudgetUsd: z.number().min(0).max(10_000).default(10) }).prefault({}),
  retention: z
    .object({
      /** Discovered leads nobody has worked on are removed after this many days. 0 = keep. */
      untouchedDays: z.number().int().min(0).max(3650).default(0),
      auditDays: z.number().int().min(30).max(3650).default(730)
    })
    .prefault({}),
  /** Cost of acquiring leads that KODE SCOUT cannot see (ads, staff), entered by the user, per month in org currency. */
  acquisitionCostPerMonth: z.number().min(0).nullable().default(null),
  priceOverrides: z.record(z.string(), z.object({ low: z.number().min(0), high: z.number().min(0) })).default({})
});
export type OrgSettings = z.output<typeof settingsSchema>;

/** Stored settings are partial. Anything missing or no longer valid falls back to its default. */
export function readSettings(raw: unknown): OrgSettings {
  const r = settingsSchema.safeParse(raw ?? {});
  return r.success ? r.data : settingsSchema.parse({});
}
