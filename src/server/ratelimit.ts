import { system } from './db';
import { AppError } from './errors';

/** Fixed-window limiter shared by every app instance. Throws 429 when the limit is passed. */
export async function rateLimit(key: string, limit: number, windowSeconds: number) {
  const bucket = Math.floor(Date.now() / 1000 / windowSeconds);
  const [r] = await system`
    insert into rate_limits (key, bucket, count) values (${`${key}:${windowSeconds}`}, ${bucket}, 1)
    on conflict (key, bucket) do update set count = rate_limits.count + 1 returning count`;
  if (r!.count > limit) throw new AppError(429, 'Too many requests. Wait a moment and try again.');
}
