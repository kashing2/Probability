import { NextResponse, type NextRequest } from 'next/server';
import { resetBody, resetPassword } from '@/server/accounts';
import { assertSameOrigin, clientIp, errorResponse } from '@/server/api';
import { rateLimit } from '@/server/ratelimit';

export async function POST(req: NextRequest) {
  try {
    assertSameOrigin(req);
    const body = resetBody.parse(await req.json().catch(() => ({})));
    await rateLimit(`auth:${clientIp(req)}`, 20, 300);
    await resetPassword(body);
    return NextResponse.json({ ok: true });
  } catch (e) {
    return errorResponse(e);
  }
}
