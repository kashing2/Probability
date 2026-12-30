import { buildEvidence } from '@/lib/analyst';
import type { AnalysisScores, Detected, EvidenceItem, Finding } from '@/lib/intel';
import type { PortfolioProject } from '@/lib/portfolio';
import type { OrgSettings } from '@/lib/settings';
import type { Business } from '@/lib/types';
import { getBusiness, orgSettings } from '../businesses';
import type { Scope, Tx } from '../db';

export interface Dossier {
  business: Business;
  sources: { provider: string; attribution: string | null; retrieved_at: string }[];
  analysis: { url: string; scores: AnalysisScores; findings: Finding[]; detected: Detected; finished_at: string | null } | null;
  evidence: EvidenceItem[];
  settings: OrgSettings;
  portfolio: PortfolioProject[];
}

/** Everything known about a business, read in one transaction so the parts agree. */
export async function dossier(sql: Tx, scope: Scope, id: string): Promise<Dossier> {
  const business = await getBusiness(sql, id);
  const [sources, [a], portfolio, settings] = await Promise.all([
    sql`select provider, attribution, retrieved_at from business_sources where business_id = ${id} order by retrieved_at desc`,
    sql`select url, scores, findings, detected, finished_at from site_analyses where business_id = ${id} and status = 'done' and site_status = 'verified' order by created_at desc limit 1`,
    sql`select * from portfolio_projects order by position, created_at`,
    orgSettings(sql, scope)
  ]);
  // JSON round trip turns dates into the strings the browser would see.
  const plain = JSON.parse(JSON.stringify({ business, sources, analysis: a ?? null, portfolio })) as Omit<Dossier, 'evidence' | 'settings'>;
  return { ...plain, settings, evidence: buildEvidence(plain) };
}
