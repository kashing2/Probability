import { NextResponse, type NextRequest } from 'next/server';
import { acceptInvite, inviteBody } from '@/server/accounts';
import { assertSameOrigin, clientIp, errorResponse } from '@/server/api';
import { sessionCookie } from '@/server/auth';
import { rateLimit } from '@/server/ratelimit';

export async function POST(req: NextRequest) {
  try {
    assertSameOrigin(req);
    const body = inviteBody.parse(await req.json().catch(() => ({})));
    await rateLimit(`auth:${clientIp(req)}`, 20, 300);

    const { token, expires } = await acceptInvite(body, {
      ip: clientIp(req),
      userAgent: req.headers.get('user-agent') ?? undefined
    });
    const res = NextResponse.json({ ok: true });
    res.cookies.set(sessionCookie(token, expires));
    return res;
  } catch (e) {
    return errorResponse(e);
  }
}
