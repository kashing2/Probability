import { NextResponse, type NextRequest } from 'next/server';
import { assertSameOrigin, errorResponse } from '@/server/api';
import { SESSION_COOKIE, sha256 } from '@/server/auth';
import { system } from '@/server/db';

export async function POST(req: NextRequest) {
  try {
    assertSameOrigin(req);
    const token = req.cookies.get(SESSION_COOKIE)?.value;
    if (token) await system`delete from sessions where token_hash = ${sha256(token)}`;
    const res = NextResponse.json({ ok: true });
    res.cookies.delete(SESSION_COOKIE);
    return res;
  } catch (e) {
    return errorResponse(e);
  }
}
