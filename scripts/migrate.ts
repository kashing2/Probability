import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import postgres from 'postgres';

/** Applies db/migrations in name order, each in its own transaction. */
export async function migrate(url: string, log: (m: string) => void = console.log) {
  const sql = postgres(url, { max: 1, onnotice: () => {} });
  try {
    await sql`create table if not exists schema_migrations (name text primary key, applied_at timestamptz not null default now())`;
    await sql`select pg_advisory_lock(727001)`;
    const done = new Set((await sql`select name from schema_migrations`).map((r) => r.name as string));
    const dir = path.join(process.cwd(), 'db/migrations');
    for (const name of (await readdir(dir)).filter((f) => f.endsWith('.sql')).sort()) {
      if (done.has(name)) continue;
      const text = await readFile(path.join(dir, name), 'utf8');
      await sql.begin(async (tx) => {
        await tx.unsafe(text);
        await tx`insert into schema_migrations (name) values (${name})`;
      });
      log(`applied ${name}`);
    }
  } finally {
    await sql.end();
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  try {
    process.loadEnvFile('.env');
  } catch {
    // Containers pass real environment variables instead of a file.
  }
  await migrate(process.env.DATABASE_URL!);
  console.log('Database is up to date.');
}
