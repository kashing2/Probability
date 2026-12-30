import postgres from 'postgres';
import { migrate } from '../../scripts/migrate';

/** Rebuilds the test database's schema once per run. Refuses any database whose name does not end in "test". */
export default async function setup() {
  const url = process.env.TEST_DATABASE_URL ?? 'postgres://scout:scout@localhost:5432/scout_test';
  if (!/_?test[\w-]*$/.test(new URL(url).pathname)) throw new Error(`Refusing to reset ${new URL(url).pathname}. Use a database named *_test.`);
  const sql = postgres(url, { max: 1, onnotice: () => {} });
  await sql`drop schema public cascade`;
  await sql`create schema public`;
  await sql.end();
  await migrate(url, () => {});
}
