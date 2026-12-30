import type { JobKind } from '@/server/queue';
import type { JobHandler } from '../types';

/** One lazy import per job kind, so a worker only loads what it runs. */
export const handlers: Partial<Record<JobKind, () => Promise<JobHandler>>> = {
  dataset_sync: async () => (await import('./dataset-sync')).datasetSync
};
