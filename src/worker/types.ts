import type { Scope } from '@/server/db';

export interface JobContext {
  id: string;
  kind: string;
  payload: Record<string, unknown>;
  /** Organisation the job belongs to. Null for installation-wide jobs such as dataset syncs. */
  scope: Scope | null;
  attempt: number;
  scheduleId: string | null;
  /** Reports progress, keeps the job alive and throws Cancelled when someone asked to stop. Call it between units of work. */
  progress(message: string, done?: number, total?: number): Promise<void>;
}
export class Cancelled extends Error {}
/** Throw for problems that another attempt cannot fix. The job fails at once instead of retrying. */
export class PermanentError extends Error {}
/** The returned object is stored as the job's result. */
export type JobHandler = (ctx: JobContext) => Promise<object | void>;

export function requireScope(ctx: JobContext): Scope {
  if (!ctx.scope) throw new PermanentError('This job needs an organisation.');
  return ctx.scope;
}
