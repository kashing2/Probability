import type { StageId, WebsiteStatus } from './stages';

/** A share with its parts, so nobody has to trust a percentage without seeing how few leads are behind it. */
export interface Rate { n: number; of: number; value: number | null }
/** value is null when there is nothing to divide by. That is "no data", not zero percent. */
export const rate = (n: number, of: number): Rate => ({ n, of, value: of > 0 ? n / of : null });
/** Below this many leads one more reply moves a percentage by five points or more. */
export const SMALL_SAMPLE = 20;

export interface Performance { id: string; leads: number; contacted: number; won: number; revenue: number }
export interface Analytics {
  /** Calendar days in Kuala Lumpur, both included. `from` is null when the organisation has no data and none was asked for. */
  period: { from: string | null; to: string; days: number };
  samples: { included: boolean; excluded: number };
  leads: {
    discovered: number; verified: number; qualified: number;
    funnel: { stage: StageId; n: number }[];
    contact: Rate; reply: Rate; meeting: Rate; proposal: Rate; closing: Rate;
    lost: { reason: string; n: number }[];
    website: { id: WebsiteStatus; n: number }[];
    bands: { id: string; n: number }[];
    industries: Performance[];
    states: Performance[];
    followUps: Record<'with' | 'without', { leads: number; reply: Rate; won: Rate }>;
  };
  money: {
    revenue: number; deals: number; averageDeal: number | null; won: number;
    /** Open deals as they stand now. A forecast, never added to revenue. */
    open: { value: number; deals: number; stages: { stage: StageId; value: number; deals: number }[] };
    services: { id: string; revenue: number; won: number; open: number }[];
    cycle: { median: number | null; low: number | null; high: number | null; n: number };
    cost: { reason: 'filtered' | 'not_configured' | 'no_period' } | { reason: null; total: number; perLead: number | null; perWon: number | null };
    /** Paid services metered by KODE SCOUT, in US dollars. Kept apart from the cost above because no exchange rate is assumed. */
    meteredUsd: number | null;
  };
  series: { unit: 'day' | 'week' | 'month'; points: { start: string; discovered: number; won: number; revenue: number }[] };
}

/**
 * What every number means. The interface shows these texts next to the numbers and src/server/analytics.ts implements them,
 * so change both together.
 *
 * Two bases are used and never mixed inside one figure:
 *  - Leads: those discovered in the period, followed up to today.
 *  - Money: deals closed in the period, whenever the lead was discovered.
 */
export const DEFINITIONS = {
  discovered: 'Leads added in this period. Merged duplicates count once.',
  verified: 'Leads whose details a person or a check has confirmed, out of all leads discovered.',
  qualified: 'Leads that reached Qualified or any later stage, now or earlier.',
  funnel: 'Leads discovered in this period that reached each stage or a later one, now or at any time before. A logged contact, reply or meeting counts even if the stage was not moved. A lead that was later lost still counts for the stages it reached.',
  contact: 'Leads we have been in touch with, out of all leads discovered.',
  reply: 'Leads that answered, out of leads we have been in touch with.',
  meeting: 'Leads with a meeting arranged or held, out of leads we have been in touch with.',
  proposal: 'Leads won, out of leads that reached Proposal Sent or later.',
  closing: 'Leads won, out of leads with a result: won or lost. Leads still in progress are not counted.',
  revenue: 'The value of deals marked as won in this period. Nothing open is included.',
  open: 'The value of all open deals as they stand today, whatever the period. It is what could be won, not what will be.',
  averageDeal: 'Revenue divided by the number of won deals in this period.',
  cycle: 'Days from discovery to winning, for leads won in this period. The median is the middle value: half took less, half took more.',
  cost: 'The monthly cost entered in Settings, shared out by day over this period, divided by leads discovered and by leads won. Ads and time that were not entered are missing from it.',
  metered: 'Paid services this workspace used in this period, as metered by KODE SCOUT. In US dollars, not added to the cost above.',
  followUps: 'Contacted leads with at least one completed follow-up, next to contacted leads with none. A promising lead also tends to get more follow-ups, so a difference does not prove that following up caused it.',
  website: 'Where the check for a website stands. Not found means a search was done. Status unknown means it was not.',
  bands: 'Opportunity scores grouped into bands. A score ranks the evidence. It is not a chance of buying.',
  performance: 'Leads discovered in this period, followed to today. Revenue is what these leads have brought in so far, so it can differ from revenue in the period.',
  services: 'Won in this period, next to what is open today.',
  service: 'Leads with a deal for this service. Leads without any deal count when the service is recommended for them.'
} as const;
export type MetricId = keyof typeof DEFINITIONS;
