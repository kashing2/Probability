import { NextResponse, type NextRequest } from 'next/server';
import { ZodError, type z } from 'zod';
import { can, type Permission } from '@/lib/permissions';
import { SESSION_COOKIE, sessionFromToken, type Session } from './auth';
import type { Scope } from './db';
import { env } from './env';
import { AppError } from './errors';
import { rateLimit } from './ratelimit';

export interface Ctx<B, Q> {
  req: NextRequest;
  session: Session;
  /** Pass to withOrg(). */
  scope: Scope;
  params: Record<string, string>;
  body: B;
  query: Q;
}

interface Options<B extends z.ZodType, Q extends z.ZodType> {
  permission: Permission;
  body?: B;
  query?: Q;
  /** Requests per minute for this route and user. Default 240. */
  limit?: number;
}

type RouteArgs = { params: Promise<Record<string, string | string[] | undefined>> };

export function errorResponse(e: unknown) {
  if (e instanceof AppError) return NextResponse.json({ error: e.message, details: e.details }, { status: e.status });
  if (e instanceof ZodError) {
    const first = e.issues[0];
    const where = first?.path.join('.');
    return NextResponse.json(
      { error: `${where ? `${where}: ` : ''}${first?.message ?? 'Invalid input'}`, details: e.issues },
      { status: 400 }
    );
  }
  const code = (e as { code?: string })?.code;
  if (code === '22P02') return NextResponse.json({ error: 'Record not found.' }, { status: 404 });
  if (code === '23503') return NextResponse.json({ error: 'A linked record does not exist.' }, { status: 409 });
  if (code === '23505') return NextResponse.json({ error: 'That already exists.' }, { status: 409 });
  console.error('[api]', e);
  return NextResponse.json({ error: 'Something went wrong on the server.' }, { status: 500 });
}

/** State-changing requests must come from this site. SameSite=Lax cookies are the first layer, this is the second. */
export function assertSameOrigin(req: NextRequest) {
  if (['GET', 'HEAD', 'OPTIONS'].includes(req.method)) return;
  const origin = req.headers.get('origin');
  const site = req.headers.get('sec-fetch-site');
  if (site && site !== 'same-origin') throw new AppError(403, 'Cross-site request refused.');
  if (origin && origin !== new URL(env.appUrl).origin && new URL(origin).host !== req.headers.get('host'))
    throw new AppError(403, 'Cross-site request refused.');
}

/**
 * The visitor's address as seen by our own proxy. Each proxy appends the address it was called from, so entries are counted
 * from the right: anything further left was sent by the visitor, who could change it on every try to escape a limit.
 */
export function clientIp(req: Pick<NextRequest, 'headers'>) {
  const chain = (req.headers.get('x-forwarded-for') ?? '').split(',').map((x) => x.trim()).filter(Boolean);
  return chain[Math.max(0, chain.length - (Number(process.env.TRUSTED_PROXIES) || 1))] ?? 'unknown';
}

/**
 * Wraps a route handler with: session check, role check, same-origin check, rate limit, input validation
 * and error mapping. Return a plain object for JSON, or a Response for anything else.
 */
export function route<B extends z.ZodType, Q extends z.ZodType>(
  opts: Options<B, Q>,
  fn: (ctx: Ctx<z.output<B>, z.output<Q>>) => Promise<unknown>
) {
  return async (req: NextRequest, args: RouteArgs) => {
    try {
      assertSameOrigin(req);
      const session = await sessionFromToken(req.cookies.get(SESSION_COOKIE)?.value);
      if (!session) throw new AppError(401, 'Sign in to continue.');
      if (!can(session.role, opts.permission)) throw new AppError(403, 'Your role does not allow this.');
      await rateLimit(`${session.userId}:${req.method}:${req.nextUrl.pathname.replace(/[0-9a-f-]{36}/g, ':id').replace(/\/\d+(?=\/|$)/g, '/:n')}`, opts.limit ?? 240, 60);
      let body: unknown;
      if (opts.body) {
        body = opts.body.parse(
          await req.json().catch(() => {
            throw new AppError(400, 'The request body is not valid JSON.');
          })
        );
      }
      const query = opts.query ? opts.query.parse(Object.fromEntries(req.nextUrl.searchParams)) : undefined;
      const params = (await args.params) as Record<string, string>;
      const result = await fn({
        req,
        session,
        scope: { orgId: session.orgId, userId: session.userId },
        params,
        body: body as z.output<B>,
        query: query as z.output<Q>
      });
      if (result instanceof Response) return result;
      return NextResponse.json(result ?? { ok: true });
    } catch (e) {
      return errorResponse(e);
    }
  };
}
