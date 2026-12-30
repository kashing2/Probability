import postgres from 'postgres';
import { env } from './env';

type Pool = postgres.Sql<{ bigint: number }>;
export type Tx = postgres.TransactionSql<{ bigint: number }>;
export type Json = postgres.JSONValue;

const globals = globalThis as unknown as { __scoutPool?: Pool };

function pool(): Pool {
  return (globals.__scoutPool ??= postgres(env.databaseUrl, {
    max: Number(process.env.DB_POOL_MAX) || 12,
    idle_timeout: 30,
    onnotice: () => {},
    types: { bigint: { to: 20, from: [20, 1700], parse: (x: string) => Number(x), serialize: (x: number) => String(x) } }
  }) as Pool);
}

/**
 * Privileged access, outside row-level security. Only for identity, the job queue, shared reference data
 * and resolving public share links. Tenant data must go through withOrg().
 */
export const system: Pool = new Proxy((() => {}) as unknown as Pool, {
  apply: (_t, _this, args) => (pool() as unknown as (...a: unknown[]) => unknown)(...args),
  get: (_t, k) => {
    const p = pool() as unknown as Record<string | symbol, unknown>;
    const v = p[k];
    return typeof v === 'function' ? (v as (...a: unknown[]) => unknown).bind(p) : v;
  }
});

export interface Scope {
  orgId: string;
  userId: string | null;
}

/**
 * Runs `fn` in a transaction as the restricted `scout_app` role with the organisation bound to the transaction.
 * Row-level security limits every query to that organisation. Keep slow work (network, AI, browser) outside.
 */
export function withOrg<T>(scope: Scope, fn: (sql: Tx) => Promise<T>): Promise<T> {
  return pool().begin(async (sql) => {
    await sql`select set_config('app.org_id', ${scope.orgId}, true), set_config('app.user_id', ${scope.userId ?? ''}, true)`;
    await sql`set local role scout_app`;
    return fn(sql as unknown as Tx);
  }) as Promise<T>;
}

export async function closeDb() {
  await globals.__scoutPool?.end({ timeout: 5 });
  globals.__scoutPool = undefined;
}

/** postgres.js needs an explicit JSON wrapper, and its JSONValue type rejects interfaces. */
export const json = (v: unknown) => v as Json;
