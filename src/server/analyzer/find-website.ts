import type { WebsiteCheck } from '@/lib/intel';
import { domainOf, isFreeMail, isHostedProfile, normalizeName, parsePhone } from '@/lib/normalize';
import { NetError, safeFetch, type SafeFetchOptions, type SafeResponse } from '../net/egress';
import { parkedReason } from './classify';

export interface SearchSubject {
  name: string;
  trading_name: string | null;
  email: string | null;
  phone: string | null;
  city: string | null;
  postcode: string | null;
  country: string;
}

/**
 * A service that can search the web or a business directory for a company's website. Only such a search allows
 * KODE SCOUT to say "not found". See web-search.ts for the one that exists.
 */
export interface WebSearchProvider {
  id: string;
  name: string;
  /** Resolves with the address, or null when the search ran and found none. Throws when it could not run. */
  findWebsite(b: SearchSubject): Promise<string | null>;
}

/** The search ran, but its best result needs a person to look at it. That is neither found nor not found. */
export class Inconclusive extends Error {}

export interface FindResult {
  url: string | null;
  /** not_found only after a completed search. Checking a few addresses is not a search. */
  status: 'found' | 'not_found' | 'unknown';
  checks: WebsiteCheck[];
}

/** Two to six addresses worth trying: the domain of the business's own email first, then its name. */
export function candidateDomains(b: Pick<SearchSubject, 'name' | 'trading_name' | 'email' | 'city'>): { check: 'email_domain' | 'name_domain'; domain: string }[] {
  const out: { check: 'email_domain' | 'name_domain'; domain: string }[] = [];
  const mail = b.email && !isFreeMail(b.email) ? domainOf(`https://${b.email.split('@')[1]}`) : null;
  if (mail) out.push({ check: 'email_domain', domain: mail });
  const stems = new Set<string>();
  const city = new Set(normalizeName(b.city ?? '').split(' '));
  for (const n of [b.name, b.trading_name]) {
    const words = normalizeName(n ?? '').split(' ').filter((w) => /^[a-z0-9]+$/.test(w));
    stems.add(words.join(''));
    stems.add(words.filter((w) => !city.has(w)).join(''));
  }
  // Very short stems belong to somebody else, very long ones to nobody.
  for (const s of [...stems].filter((x) => x.length >= 5 && x.length <= 40).slice(0, 2)) for (const tld of ['com.my', 'my', 'com']) out.push({ check: 'name_domain', domain: `${s}.${tld}` });
  return out.filter((c, i) => out.findIndex((x) => x.domain === c.domain) === i).slice(0, 6);
}

const plain = (html: string) =>
  html.slice(0, 1_000_000).replace(/<(script|style|noscript|svg)\b[\s\S]*?<\/\1\s*>/gi, ' ').replace(/<[^>]{0,2000}>/g, ' ').replace(/&nbsp;|&#160;/g, ' ').replace(/&amp;/g, '&').replace(/&#0?39;|&rsquo;/g, "'").replace(/\s+/g, ' ').trim();

/**
 * Is this page the website of this business? A guessed domain may belong to a namesake abroad, so the name must appear
 * in full and something must tie it to the same company: its phone number, its town, or its own email domain.
 */
export function matchSite(b: SearchSubject, html: string, via: 'email_domain' | 'name_domain'): { ok: boolean; reason: string } {
  const title = plain(/<title[^>]*>([\s\S]{0,400}?)<\/title>/i.exec(html)?.[1] ?? '');
  const text = plain(html);
  if (parkedReason({ title, text, textLength: text.length, scripts: [...html.matchAll(/(?:src|href)=["']([^"']{1,300})/gi)].slice(0, 200).map((m) => m[1]!), frames: [], passwordFields: 0, navLinks: 0, links: [] })) return { ok: false, reason: 'a parked or empty page' };
  const names = [b.name, b.trading_name].map((n) => normalizeName(n ?? '')).filter((n) => n.length >= 4);
  const has = (where: string, n: string) => ` ${normalizeName(where)} `.includes(` ${n} `) || (n.length >= 8 && normalizeName(where).replace(/ /g, '').includes(n.replace(/ /g, '')));
  const inTitle = names.some((n) => has(title, n));
  const inText = inTitle || names.some((n) => has(text.slice(0, 100_000), n));
  const phone = parsePhone(b.phone, b.country)?.e164.replace(/^\+60|^\+/, '');
  const phoneHit = !!phone && phone.length >= 7 && `${html.slice(0, 1_000_000)}`.replace(/[\s().-]/g, '').includes(phone);
  const placeHit = [b.city, b.postcode].some((x) => x && x.length >= 4 && ` ${normalizeName(text)} `.includes(` ${normalizeName(x)} `));
  if (phoneHit && inText) return { ok: true, reason: 'the page shows the same name and phone number' };
  if (via === 'email_domain' && inText) return { ok: true, reason: 'the page shows the same name on the domain of its email address' };
  if (inTitle && placeHit) return { ok: true, reason: 'the page title carries the same name and the page mentions the same place' };
  return { ok: false, reason: inText ? 'the name appears, but nothing ties the page to this business' : 'the page does not mention this business' };
}

export async function findWebsite(b: SearchSubject, o: { providers?: WebSearchProvider[]; fetch?: (url: string, o?: SafeFetchOptions) => Promise<SafeResponse>; onProgress?: (m: string) => Promise<void> | void } = {}): Promise<FindResult> {
  const checks: WebsiteCheck[] = [];
  const note = (check: string, result: WebsiteCheck['result'], detail: string) => checks.push({ check, result, detail, at: new Date().toISOString() });
  const get = o.fetch ?? safeFetch;

  for (const c of candidateDomains(b)) {
    await o.onProgress?.(`Checking ${c.domain}`);
    try {
      const r = await get(`https://${c.domain}/`, { timeoutMs: 9000, maxBytes: 1_500_000 }).catch((e) => {
        // Small sites are often reachable over plain HTTP only.
        if (e instanceof NetError && (e.reason === 'refused' || e.reason === 'tls')) return get(`http://${c.domain}/`, { timeoutMs: 9000, maxBytes: 1_500_000 });
        throw e;
      });
      if (r.status >= 400) {
        note(c.check, 'error', `${c.domain} answered HTTP ${r.status}, so the page could not be compared.`);
        continue;
      }
      if (isHostedProfile(r.url)) {
        note(c.check, 'not_found', `${c.domain} forwards to a profile on another platform.`);
        continue;
      }
      const m = matchSite(b, r.text(), c.check);
      note(c.check, m.ok ? 'found' : 'not_found', `${c.domain}: ${m.reason}.`);
      if (m.ok) return { url: new URL('/', r.url).toString(), status: 'found', checks };
    } catch (e) {
      if (!(e instanceof NetError)) throw e;
      // A name that does not exist is an answer. Everything else leaves the question open.
      note(c.check, e.reason === 'dns' ? 'not_found' : 'error', e.message);
    }
  }

  let searched = false;
  for (const p of o.providers ?? []) {
    await o.onProgress?.(`Searching with ${p.name}`);
    try {
      const url = await p.findWebsite(b);
      searched = true;
      if (url && !isHostedProfile(url)) {
        note(p.id, 'found', `${p.name} lists ${domainOf(url) ?? url}.`);
        return { url, status: 'found', checks };
      }
      note(p.id, 'not_found', `${p.name} was searched and lists no website.`);
    } catch (e) {
      note(p.id, 'error', e instanceof Inconclusive ? e.message : `${p.name} could not be searched: ${e instanceof Error ? e.message : 'unknown error'}.`);
    }
  }
  if (!o.providers?.length) note('web_search', 'not_run', 'No search service is connected, so a website may exist that was not found.');
  return { url: null, status: searched ? 'not_found' : 'unknown', checks };
}
