/**
 * Loads open business listings, boundaries and main roads into the database.
 *   npm run data:sync                          full country (MY)
 *   npm run data:sync -- --parts=places        one part only
 *   npm run data:sync -- --country=SG
 */
try {
  process.loadEnvFile('.env');
} catch {}
const { syncDataset } = await import('../src/server/datasets/sync');
const { closeDb } = await import('../src/server/db');
const arg = (k: string) => process.argv.find((a) => a.startsWith(`--${k}=`))?.split('=')[1];
const t = Date.now();
const r = await syncDataset({
  country: arg('country') ?? 'MY',
  parts: arg('parts')?.split(',') as never,
  log: (m, d, n) => console.log(`${((Date.now() - t) / 1000).toFixed(0)}s  ${m}${n ? `  ${d}/${n}` : ''}`)
});
console.log(`Overture ${r.release}: ${r.rows} listings in ${((Date.now() - t) / 1000).toFixed(0)}s`);
await closeDb();
export {};
