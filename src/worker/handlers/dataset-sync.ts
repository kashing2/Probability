import { syncDataset } from '@/server/datasets/sync';
import type { JobHandler } from '../types';

/** Refreshes open listings, boundaries and roads for one country. */
export const datasetSync: JobHandler = async (ctx) => {
  const country = String(ctx.payload.country ?? 'MY');
  const parts = ctx.payload.parts as ('divisions' | 'roads' | 'places')[] | undefined;
  return syncDataset({ country, parts, log: (m, d, t) => ctx.progress(m, d, t) });
};
