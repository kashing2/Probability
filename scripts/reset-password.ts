/** For an owner who is locked out: npm run reset-password -- name@example.com. Needs access to the server, and prints a one-time link. */
import { existsSync } from 'node:fs';

if (existsSync('.env')) process.loadEnvFile('.env');
const { createReset } = await import('../src/server/accounts');
const { closeDb, system } = await import('../src/server/db');
const { env } = await import('../src/server/env');
const email = process.argv[2] ?? '';
const [u] = await system`select id from users where lower(email) = lower(${email})`;
if (u) console.log(`Open this link within a day. It works once.\n${env.appUrl.replace(/\/$/, '')}/reset/${await createReset(u.id as string, null)}`);
else console.error(email ? `There is no account for ${email}.` : 'Add the email address of the account.');
await closeDb();
process.exitCode = u ? 0 : 1;
