import { hostname } from 'node:os';
import { system } from '@/server/db';
import { handlers } from './handlers';
import { claim, recoverStale, run } from './runner';
import { heartbeat, tickRetention, tickSchedules } from './scheduler';

try {
  process.loadEnvFile('.env');
} catch {
  // Containers pass real environment variables.
}

const CONCURRENCY = Number(process.env.WORKER_CONCURRENCY) || 2;
const POLL_MS = 5_000;
const workerId = `${hostname()}:${process.pid}`;
const kinds = Object.keys(handlers);
let stopping = false;
let wake = () => {};

const listener = await system.listen('scout_jobs', () => wake());
const housekeeping = setInterval(() => {
  void recoverStale().catch((e) => console.error('[worker] recover', e));
  void tickSchedules().then(tickRetention).catch((e) => console.error('[worker] schedules', e));
  void heartbeat(workerId).catch((e) => console.error('[worker] heartbeat', e));
}, 20_000);
await heartbeat(workerId);
await recoverStale();
await tickSchedules();
await tickRetention();

async function loop() {
  while (!stopping) {
    const job = await claim(kinds).catch((e) => (console.error('[worker] claim', e), null));
    if (!job) {
      await new Promise<void>((r) => {
        const t = setTimeout(r, POLL_MS);
        const prev = wake;
        wake = () => (clearTimeout(t), prev(), r());
      });
      continue;
    }
    const t = Date.now();
    const load = handlers[job.kind as keyof typeof handlers];
    const outcome = await run(job, await load?.());
    console.log(`[worker] ${job.kind} ${job.id} ${outcome} in ${Date.now() - t} ms`);
  }
}

for (const sig of ['SIGTERM', 'SIGINT'] as const)
  process.on(sig, () => {
    // Finish the current jobs, take no new ones.
    stopping = true;
    clearInterval(housekeeping);
    void listener.unlisten();
    wake();
  });

console.log(`[worker] ready, ${CONCURRENCY} at a time: ${kinds.join(', ')}`);
await Promise.all(Array.from({ length: CONCURRENCY }, loop));
await system`delete from worker_heartbeats where id = ${workerId}`;
await system.end({ timeout: 5 });
