import type { Criteria, PlaceRef } from '@/lib/query';
import type { PolicyInfo } from '@/lib/discovery';
import type { Scope } from '../db';

export interface Listing {
  id: string;
  name: string;
  category: string | null;
  industry: string | null;
  address: string | null;
  city: string | null;
  postcode: string | null;
  state: string | null;
  district: string | null;
  lat: number | null;
  lng: number | null;
  website: string | null;
  email: string | null;
  phone: string | null;
  socials: string[];
  rating: number | null;
  review_count: number | null;
  opening_hours: string | null;
  confidence: number | null;
  updated_at: string | null;
  source_url: string | null;
  licence: string;
  attribution: string;
}
export interface ListingPage {
  items: Listing[];
  total: number | null;
}
export interface DiscoveryProvider {
  id: string;
  name: string;
  description: string;
  /** What the source allows us to do with its data. Shown to users and enforced on save, export and retention. */
  policy: PolicyInfo;
  status(): Promise<{ available: boolean; detail: string }>;
  search(c: Criteria, o: { limit: number; offset: number; scope: Scope; place: PlaceRef | null }): Promise<ListingPage>;
  /** Fetches full records for saving. */
  get(ids: string[], scope: Scope): Promise<Listing[]>;
}
