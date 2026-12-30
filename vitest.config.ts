import path from 'node:path';
import { defineConfig } from 'vitest/config';

const alias = { '@': path.resolve(import.meta.dirname, 'src') };
export default defineConfig({
  resolve: { alias },
  test: {
    projects: [
      { resolve: { alias }, test: { name: 'unit', include: ['tests/unit/**/*.test.ts'], environment: 'node' } },
      {
        resolve: { alias },
        // Runs against a real PostgreSQL database (TEST_DATABASE_URL). Files share it, so they run one at a time.
        test: { name: 'integration', include: ['tests/integration/**/*.test.ts'], environment: 'node', globalSetup: ['tests/integration/setup.ts'], fileParallelism: false, testTimeout: 30_000, hookTimeout: 60_000, env: { DATABASE_URL: process.env.TEST_DATABASE_URL ?? 'postgres://scout:scout@localhost:5432/scout_test', STORAGE_DIR: './var/test-storage' } }
      }
    ]
  }
});
