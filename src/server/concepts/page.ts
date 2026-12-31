import { createHash } from 'node:crypto';
import { renderConcept } from '@/lib/concepts/render';
import type { ConceptContent, ConceptFacts, DirectionId, Lang } from '@/lib/concepts/schema';
import { fontCss } from './fonts';

export interface PageInput {
  content: ConceptContent;
  direction: DirectionId;
  language: Lang;
  org: string;
  facts: ConceptFacts;
  mode: 'preview' | 'public' | 'export';
}

/** The finished page with its fonts embedded. */
export async function conceptPage(i: PageInput): Promise<string> {
  // The first pass shows which characters the page needs.
  const plain = renderConcept(i.content, i);
  return renderConcept(i.content, { ...i, fontCss: await fontCss(i.direction, plain) });
}

const hash = (s: string) => `'sha256-${createHash('sha256').update(s).digest('base64')}'`;
const block = (html: string, tag: string) => {
  const from = html.indexOf(`<${tag}>`) + tag.length + 2;
  return html.slice(from, html.indexOf(`</${tag}>`, from));
};
/**
 * Only this page's own style and script may run, nothing may be loaded and nothing may be sent. The sandbox gives the page an
 * opaque origin, so even a hole in the escaping could not reach a signed-in session. allow-forms is needed for the demo form's
 * submit event; form-action 'none' still stops a real submission.
 */
export function conceptCsp(html: string, ancestors: "'none'" | "'self'") {
  return [
    "default-src 'none'", `style-src ${hash(block(html, 'style'))}`, `script-src ${hash(block(html, 'script'))}`, 'font-src data:', 'img-src data:', "base-uri 'none'", "form-action 'none'",
    `frame-ancestors ${ancestors}`, 'sandbox allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox'
  ].join('; ');
}

export function htmlResponse(html: string, o: { ancestors: "'none'" | "'self'"; status?: number; csp?: string }) {
  return new Response(html, {
    status: o.status ?? 200,
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'content-security-policy': o.csp ?? conceptCsp(html, o.ancestors),
      'x-robots-tag': 'noindex, nofollow, noarchive',
      'referrer-policy': 'no-referrer',
      'x-content-type-options': 'nosniff',
      ...(o.ancestors === "'none'" ? { 'x-frame-options': 'DENY' } : {}),
      'cache-control': 'private, no-store'
    }
  });
}
