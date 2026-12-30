import type { ScoreBreakdown, WebsiteCheck } from './intel';
import type { StageId, WebsiteStatus } from './stages';

/** A business as the API returns it. Lists omit the fields marked "detail only". */
export interface Business {
  id: string;
  name: string;
  trading_name: string | null;
  industry: string | null;
  category: string | null;
  country: string;
  state: string | null;
  city: string | null;
  district: string | null;
  postcode: string | null;
  address: string | null;
  lat: number | null;
  lng: number | null;
  website_url: string | null;
  website_domain: string | null;
  email: string | null;
  phone: string | null;
  whatsapp_url: string | null;
  socials: { network: string; url: string }[];
  rating: number | null;
  review_count: number | null;
  website_status: WebsiteStatus;
  website_checked_at: string | null;
  digital_maturity: number | null;
  opportunity_score: number | null;
  score_confidence: number | null;
  recommended_services: string[];
  scope_low: number | null;
  scope_high: number | null;
  stage: StageId;
  stage_changed_at: string;
  board_position: number;
  lost_reason: string | null;
  assigned_to: string | null;
  tags: string[];
  do_not_contact: boolean;
  acquisition_source: string;
  is_sample: boolean;
  discovered_at: string;
  verified_at: string | null;
  updated_at: string;
  /** Lists: sum of open deals, next follow-up and last contact. */
  open_value?: number;
  next_follow_up?: string | null;
  last_contact_at?: string | null;
  /** Detail only. */
  score_breakdown?: ScoreBreakdown | null;
  website_checks?: WebsiteCheck[];
  opening_hours?: string | null;
  dnc_reason?: string | null;
  source_confidence?: number | null;
  retain_until?: string | null;
}

export interface Member {
  id: string;
  name: string;
  email: string;
  role: string;
}
export interface Deal {
  id: string;
  business_id: string;
  title: string;
  service: string | null;
  value: number;
  status: 'open' | 'won' | 'lost';
  expected_close: string | null;
  closed_at: string | null;
  lost_reason: string | null;
  owner_id: string | null;
}
export interface Activity {
  id: string;
  business_id: string;
  type: string;
  direction: 'in' | 'out' | null;
  outcome: string | null;
  body: string | null;
  meta: Record<string, unknown>;
  user_id: string | null;
  at: string;
}
export interface FollowUp {
  id: string;
  business_id: string;
  business_name?: string;
  kind: string;
  title: string;
  due_at: string;
  assigned_to: string | null;
  done_at: string | null;
  outcome: string | null;
}
