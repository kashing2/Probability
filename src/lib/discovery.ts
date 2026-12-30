import type { Criteria } from './query';
import type { ServiceId } from './taxonomy';

export interface PolicyInfo {
  licence: string;
  licenceUrl: string;
  attribution: string;
  storable: boolean;
  retentionDays: number | null;
  exportAllowed: boolean;
  cost: string;
}
export interface ProviderInfo {
  id: string;
  name: string;
  description: string;
  policy: PolicyInfo;
  available: boolean;
  detail: string;
}
export interface DiscoveryItem {
  id: string;
  name: string;
  category: string | null;
  industry: string | null;
  address: string | null;
  city: string | null;
  state: string | null;
  lat: number | null;
  lng: number | null;
  website: string | null;
  email: string | null;
  phone: string | null;
  socials: string[];
  rating: number | null;
  review_count: number | null;
  updated_at: string | null;
  source_url: string | null;
  attribution: string;
  /** Preliminary: from the listing alone, before any website is analysed. */
  score: number;
  score_confidence: number;
  services: ServiceId[];
  saved_as: string | null;
}
export interface DiscoveryResult {
  provider: { id: string; name: string; policy: PolicyInfo };
  criteria: Criteria;
  language: string;
  engine: 'rules' | 'ai';
  notes: string[];
  items: DiscoveryItem[];
  total: number | null;
}
export interface SaveResult {
  created: number;
  matched: number;
  items: { id: string; listing: string; name: string; status: 'created' | 'matched'; duplicates: number }[];
  skipped: { id: string; name: string; reason: string }[];
}
