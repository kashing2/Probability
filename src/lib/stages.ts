export const STAGES = [
  { id: 'discovered', label: 'Discovered', color: '#71717a' },
  { id: 'qualified', label: 'Qualified', color: '#8b8ba0' },
  { id: 'review', label: 'Ready for Review', color: '#a78bfa' },
  { id: 'contacted', label: 'Contacted', color: '#8b5cf6' },
  { id: 'replied', label: 'Replied', color: '#7c6cf5' },
  { id: 'interested', label: 'Interested', color: '#6d7ff2' },
  { id: 'meeting', label: 'Meeting Scheduled', color: '#5b93ea' },
  { id: 'proposal', label: 'Proposal Sent', color: '#4aa5d8' },
  { id: 'negotiation', label: 'Negotiation', color: '#3fb3b0' },
  { id: 'won', label: 'Won', color: '#3fb27f' },
  { id: 'lost', label: 'Lost', color: '#c65b5b' },
  { id: 'later', label: 'Follow-up Later', color: '#b08a4a' },
  { id: 'dnc', label: 'Do Not Contact', color: '#7f3b3b' }
] as const;
export type StageId = (typeof STAGES)[number]['id'];
export const STAGE_IDS = STAGES.map((s) => s.id) as [StageId, ...StageId[]];
export const stageById = Object.fromEntries(STAGES.map((s) => [s.id, s])) as Record<StageId, (typeof STAGES)[number]>;
/** Stages a lead passes through on the way to a sale, in order. Used for the funnel. */
export const FUNNEL: StageId[] = ['discovered', 'qualified', 'review', 'contacted', 'replied', 'interested', 'meeting', 'proposal', 'negotiation', 'won'];

export const LOST_REASONS = ['Price', 'No budget now', 'Chose a competitor', 'No response', 'Not the decision maker', 'No need', 'Timing', 'Other'] as const;

export const WEBSITE_STATUS = {
  verified: { label: 'Website verified', color: '#3fb27f' },
  not_found: { label: 'Not found after search', color: '#e5484d' },
  unavailable: { label: 'Temporarily unavailable', color: '#e08a3c' },
  inaccessible: { label: 'Inaccessible', color: '#e08a3c' },
  unknown: { label: 'Status unknown', color: '#71717a' }
} as const;
export type WebsiteStatus = keyof typeof WEBSITE_STATUS;

/** Labels for the 0-100 opportunity score. A score ranks evidence; it is not a probability of purchase. */
export const SCORE_BANDS = [
  { min: 85, id: 'high', label: 'High Priority', color: '#e5484d' },
  { min: 70, id: 'strong', label: 'Strong Opportunity', color: '#f0743e' },
  { min: 50, id: 'review', label: 'Worth Reviewing', color: '#e0a13c' },
  { min: 30, id: 'low', label: 'Low Priority', color: '#8b8ba0' },
  { min: 0, id: 'limited', label: 'Limited Evidence', color: '#5c5c66' }
] as const;
export const scoreBand = (s: number) => SCORE_BANDS.find((b) => s >= b.min) ?? SCORE_BANDS[4];
