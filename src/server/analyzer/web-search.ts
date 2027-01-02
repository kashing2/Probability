import { isHostedProfile, normalizeName } from '@/lib/normalize';
import { recordUsage } from '../ai/gateway';
import { withOrg, type Scope } from '../db';
import { env } from '../env';
import { NetError, safeFetch, type SafeFetchOptions, type SafeResponse } from '../net/egress';
import { Inconclusive, matchSite, type SearchSubject, type WebSearchProvider } from './find-website';

/**
 * Tavily, a web search API with a free monthly allowance. Written against the request format of its official client
 * (tavily-python 0.8.5). A search result is only a lead: the page itself has to show that it belongs to the business.
 */
const ENDPOINT = 'https://api.tavily.com/search';
const COUNTRY: Record<string, string> = { MY: 'malaysia', SG: 'singapore' };
interface Hit { title?: string; url?: string; content?: string }
type Get = (url: string, o?: SafeFetchOptions) => Promise<SafeResponse>;

export const searchesThisMonth = (scope: Scope) =>
  withOrg(scope, async (sql) => (await sql`select count(*)::int as n from usage_events where provider = 'tavily' and at >= date_trunc('month', now())`)[0]!.n as number);

async function search(scope: Scope, b: SearchSubject): Promise<Hit[]> {
  if ((await searchesThisMonth(scope)) >= env.tavilyMonthlyLimit) throw new Error(`this month's limit of ${env.tavilyMonthlyLimit} searches is used up`);
  // Recorded before the call, because a request that times out may still count.
  await recordUsage(scope, { provider: 'tavily', operation: 'website_search', units: { calls: 1 } });
  const res = await fetch(ENDPOINT, {
    method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${env.tavilyKey}` }, signal: AbortSignal.timeout(20_000),
    body: JSON.stringify({ query: [b.name, b.city, 'official website'].filter(Boolean).join(' '), search_depth: 'basic', topic: 'general', max_results: 10, ...(COUNTRY[b.country] && { country: COUNTRY[b.country] }) })
  }).catch(() => null);
  if (!res) throw new Error('the service could not be reached');
  if (res.status === 401) throw new Error('the service refused the key');
  if ([403, 429, 432, 433].includes(res.status)) throw new Error('the service reports that its limit is reached');
  if (!res.ok) throw new Error(`the service answered HTTP ${res.status}`);
  const j = (await res.json().catch(() => null)) as { results?: Hit[] } | null;
  if (!Array.isArray(j?.results)) throw new Error('the service gave an answer that could not be read');
  return j.results;
}

/** Goes through the results in order. Throws Inconclusive when one may be the website but the page does not prove it. */
export async function pickSite(b: SearchSubject, hits: Hit[], get: Get = safeFetch): Promise<string | null> {
  const names = [b.name, b.trading_name].map((n) => normalizeName(n ?? '').replace(/ /g, '')).filter((n) => n.length >= 4);
  // Without a usable name every result would be skipped, and that is not the same as finding nothing.
  if (!names.length) throw new Inconclusive('The name is too short to compare with search results. Look for the website by hand.');
  const mentions = (s: string) => { const t = normalizeName(s).replace(/ /g, ''); return names.some((n) => t.includes(n)); };
  const seen = new Set<string>();
  let maybe: string | null = null;
  for (const h of hits) {
    const u = URL.canParse(h.url ?? '') ? new URL(h.url!) : null;
    if (!u || !/^https?:$/.test(u.protocol) || seen.has(u.hostname) || isHostedProfile(u.href)) continue;
    const ownName = mentions(u.hostname.replace(/^www\./, '').split('.')[0]!);
    if (!ownName && !mentions(`${h.title ?? ''} ${h.content ?? ''}`)) continue;
    if (seen.size >= 5) break;
    seen.add(u.hostname);
    const host = u.hostname.replace(/^www\./, '');
    try {
      // The home page decides. A directory names the business on an inner page, but not on its own front page.
      const r = await get(`${u.origin}/`, { timeoutMs: 9000, maxBytes: 1_500_000 });
      if (r.status < 400) {
        if (isHostedProfile(r.url)) continue;
        const m = matchSite(b, r.text(), 'name_domain');
        if (m.ok) return new URL('/', r.url).toString();
        if (ownName || m.reason.startsWith('the name appears')) maybe ??= host;
        continue;
      }
    } catch (e) {
      if (!(e instanceof NetError)) throw e;
    }
    // Could not be opened. An inner page elsewhere is most likely a listing; a front page may well be the business.
    if (ownName || u.pathname === '/') maybe ??= host;
  }
  if (maybe) throw new Inconclusive(`${maybe} may be the website of this business, but the page does not prove it. Open it and decide.`);
  return null;
}

export const tavily = (scope: Scope): WebSearchProvider => ({ id: 'tavily', name: 'Tavily', findWebsite: async (b) => pickSite(b, await search(scope, b)) });

/** Search services configured for this installation. */
export const searchProviders = (scope: Scope): WebSearchProvider[] => (env.tavilyKey ? [tavily(scope)] : []);
