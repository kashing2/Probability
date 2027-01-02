/**
 * Saves the database and the stored files, and restores them into an empty database.
 *   npm run backup                              writes var/backups/<time>/ and keeps the newest 14
 *   npm run backup -- --out=/mnt/disk --keep=30
 *   npm run backup -- --restore=var/backups/<time>   into DATABASE_URL (must be empty) and STORAGE_DIR (must be empty)
 *
 * Open listings, boundaries and map layers are left out, because "npm run data:sync" loads them again. That keeps a
 * backup small. Needs pg_dump and pg_restore of the server's version or newer, and tar.
 */
import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { chmod, mkdir, readdir, rename, rm, stat } from 'node:fs/promises';
import path from 'node:path';
import postgres from 'postgres';

try {
  process.loadEnvFile('.env');
} catch {}
const arg = (k: string) => process.argv.find((a) => a.startsWith(`--${k}=`))?.slice(k.length + 3);
const storage = path.resolve(process.env.STORAGE_DIR || './var/storage');
const url = process.env.DATABASE_URL!;
// The password travels in the environment, so it does not show in the process list.
const u = new URL(url);
const env = { ...process.env, PGPASSWORD: decodeURIComponent(u.password) };
u.password = '';
const db = u.href;
const run = (cmd: string, args: string[]) =>
  new Promise<void>((ok, no) =>
    spawn(cmd, args, { env, stdio: ['ignore', 'inherit', 'inherit'] })
      .on('error', (e) => no(new Error(`${cmd} could not start: ${e.message}`)))
      .on('exit', (code) => (code ? no(new Error(`${cmd} stopped with code ${code}.`)) : ok()))
  );
const files = async (dir: string) => (existsSync(dir) ? readdir(dir) : []);

const from = arg('restore');
if (from) {
  if (!existsSync(path.join(from, 'database.dump'))) throw new Error(`There is no backup in ${from}.`);
  const sql = postgres(url, { max: 1, onnotice: () => {} });
  try {
    const [t] = await sql`select count(*)::int as n from pg_tables where schemaname = 'public' and tablename <> 'spatial_ref_sys'`;
    if (t!.n) throw new Error('The database already has tables. Restore into a new, empty database.');
    if ((await files(storage)).length) throw new Error(`${storage} is not empty. Point STORAGE_DIR at a new folder.`);
    // The role belongs to the server and not to one database, so a dump does not hold it.
    await sql`do $$ begin if not exists (select 1 from pg_roles where rolname = 'scout_app') then create role scout_app nologin; end if; execute format('grant scout_app to %I', current_user); end $$`;
  } finally {
    await sql.end();
  }
  await run('pg_restore', ['--no-owner', '--exit-on-error', '--single-transaction', '-d', db, path.join(from, 'database.dump')]);
  await mkdir(storage, { recursive: true });
  await run('tar', ['-xzf', path.join(from, 'files.tar.gz'), '-C', storage]);
  console.log('Restored. Run "npm run data:sync" to load the open listings and the map again.');
} else {
  const root = path.resolve(arg('out') ?? './var/backups');
  const keep = Math.max(1, Number(arg('keep')) || 14);
  const name = new Date().toISOString().slice(0, 19).replace(/:/g, '-');
  const part = path.join(root, `${name}.part`);
  await mkdir(part, { recursive: true });
  await chmod(part, 0o700); // It holds every lead, message and password hash.
  await mkdir(storage, { recursive: true });
  const shared = ['open_place*', 'geo_*', 'map_*', 'dataset_syncs'].map((t) => `--exclude-table-data=public.${t}`);
  await run('pg_dump', ['-Fc', '--no-owner', ...shared, '-f', path.join(part, 'database.dump'), db]);
  await run('tar', ['-czf', path.join(part, 'files.tar.gz'), '-C', storage, '.']);
  // Renamed last, so a folder without ".part" is always complete.
  await rename(part, path.join(root, name));
  const done = (await readdir(root)).filter((f) => /^\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d$/.test(f)).sort();
  for (const old of done.slice(0, -keep)) await rm(path.join(root, old), { recursive: true });
  const size = (await Promise.all(['database.dump', 'files.tar.gz'].map((f) => stat(path.join(root, name, f))))).reduce((s, f) => s + f.size, 0);
  console.log(`Saved ${path.join(root, name)} (${(size / 1e6).toFixed(1)} MB). ${Math.min(done.length, keep)} kept.`);
}
