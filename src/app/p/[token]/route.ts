import type { NextRequest } from 'next/server';
import { clientIp } from '@/server/api';
import { countView, resolveLink } from '@/server/concepts/links';
import { htmlResponse } from '@/server/concepts/page';
import { loadPage } from '@/server/concepts/service';
import { AppError } from '@/server/errors';
import { rateLimit } from '@/server/ratelimit';

/** The same page for unknown, expired and revoked links, so it does not reveal which addresses once worked. */
const NOTICE = (title: string, lines: string[]) =>
  `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow"><title>${title}</title><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#f4f2ee;color:#1d1c1a;font:17px/1.6 system-ui,-apple-system,'PingFang SC','Noto Sans CJK SC',sans-serif}main{max-width:30em;padding:32px}h1{font-size:26px;line-height:1.25;font-weight:600;margin:0 0 16px}p{margin:0 0 10px;color:#55524c}</style></head><body><main><h1>${title}</h1>${lines.join('')}</main><script></script></body></html>`;
const gone = () => htmlResponse(NOTICE('This link is not available', ['<p>It may have expired. Ask the person who sent it for a new one.</p>', '<p lang="zh-Hans">此链接无法使用，可能已经过期。请向发送者索取新的链接。</p>', '<p lang="ms">Pautan ini tidak tersedia. Mungkin sudah tamat tempoh. Minta pautan baharu daripada pengirim.</p>']), { ancestors: "'none'", status: 404 });

/** Chat apps and crawlers fetch a link to draw its preview. Those visits are not people looking at the concept. */
const ROBOT = /bot|crawl|spider|slurp|preview|whatsapp|facebookexternalhit|curl|wget|headless/i;

export async function GET(req: NextRequest, { params }: { params: Promise<{ token: string }> }) {
  try {
    await rateLimit(`public:${clientIp(req)}`, 120, 60);
    const link = await resolveLink((await params).token);
    if (!link) return gone();
    const { html } = await loadPage(link.scope, link.conceptId, 'public');
    if (!ROBOT.test(req.headers.get('user-agent') ?? '') && !req.headers.get('sec-purpose')) await countView(link.linkId);
    return htmlResponse(html, { ancestors: "'none'" });
  } catch (e) {
    if (e instanceof AppError && e.status === 429) return htmlResponse(NOTICE('Too many visits', ['<p>Wait a minute and open the link again.</p>']), { ancestors: "'none'", status: 429 });
    if (e instanceof AppError && e.status === 404) return gone();
    console.error('[public concept]', e);
    return htmlResponse(NOTICE('This page could not be shown', ['<p>Please try again in a moment.</p>']), { ancestors: "'none'", status: 500 });
  }
}
