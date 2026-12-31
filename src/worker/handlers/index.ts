import type { JobKind } from '@/server/queue';
import type { JobHandler } from '../types';

/** One lazy import per job kind, so a worker only loads what it runs. */
export const handlers: Partial<Record<JobKind, () => Promise<JobHandler>>> = {
  dataset_sync: async () => (await import('./dataset-sync')).datasetSync,
  analyze_site: async () => (await import('./analyze-site')).analyzeSiteJob,
  discovery_run: async () => (await import('./discovery-run')).discoveryRun,
  retention: async () => (await import('./retention')).retention,
  rescore: async () => (await import('./rescore')).rescoreAll,
  concept_screenshots: async () => (await import('./concept-screenshots')).conceptScreenshots,
  concept_export: async () => (await import('./concept-export')).conceptExport
};
