import { findPhoneNumbersInText, type CountryCode } from 'libphonenumber-js';
import type { Detected } from '@/lib/intel';
import { cleanEmail, parsePhone, socialNetwork } from '@/lib/normalize';
import type { LinkFact, PageFacts } from './types';
import { BOOKING_PROVIDERS, BOOKING_WORDS, CART_WORDS, MARKETPLACES, SHOP_WORDS, STORE_PLATFORMS, technologies } from './vocab';

export const hostOf = (u: string) => {
  try {
    return new URL(u).hostname.toLowerCase();
  } catch {
    return '';
  }
};
const named = (list: [RegExp, string][], url: string) => {
  const h = hostOf(url);
  return h ? list.find(([r]) => r.test(h))?.[1] : undefined;
};
export const isWhatsApp = (href: string) => /^whatsapp:/i.test(href) || /(^|\.)(wa\.me|whatsapp\.com|wasap\.my|wa\.link|wassap\.my)$/.test(hostOf(href));
const isDirect = (href: string) => /^(tel|mailto|sms):/i.test(href) || isWhatsApp(href);

/** Official WhatsApp address for the number in a link, or the link itself when it hides the number. */
function whatsappUrl(href: string, country: string): string | null {
  const n = /(?:wa\.me\/|phone=|wasap\.my\/)\+?(\d{8,15})/i.exec(href)?.[1];
  if (!n) return /^https?:/.test(href) && /wa\.link|wa\.me\/(message|qr)\//.test(href) ? href : null;
  const p = parsePhone(n.startsWith('0') ? n : `+${n}`, country);
  return p ? `https://wa.me/${p.e164.slice(1)}` : null;
}

export interface FlowResult {
  /** yes: seen on the page. unclear: something hints at it but one page load cannot prove it. */
  state: 'yes' | 'unclear' | 'no';
  detail: string;
  providers: string[];
}

/**
 * Online booking means the visitor can pick or request a slot on a page or form. A WhatsApp or phone link is a chat,
 * not a booking system, even when the button says "Book now".
 */
export function detectBooking(p: Pick<PageFacts, 'links' | 'buttons' | 'forms' | 'frames'>, pageUrl: string): FlowResult {
  const providers = [...new Set([...p.links.map((l) => l.href), ...p.frames].map((u) => named(BOOKING_PROVIDERS, u)).filter((x) => !!x) as string[])];
  if (providers.length) return { state: 'yes', providers, detail: `The page links to online booking through ${providers.join(', ')}.` };
  const form = p.forms.find((f) => !f.search && !f.password && f.fields >= 2 && (BOOKING_WORDS.test(f.text) || BOOKING_WORDS.test(f.action)) && (f.date || f.textarea || f.fields >= 3));
  if (form) return { state: 'yes', providers, detail: form.date ? 'The page has a booking form with a date or time field.' : 'The page has a booking request form.' };
  const words = p.links.filter((l) => l.text.length < 80 && BOOKING_WORDS.test(l.text));
  const page = words.find((l) => /^https?:/.test(l.href) && !isDirect(l.href) && !samePage(l.href, pageUrl) && !socialNetwork(l.href));
  if (page) return { state: 'yes', providers, detail: `The page links to a booking page ("${page.text}").` };
  const chat = words.find((l) => isDirect(l.href));
  const button = p.buttons.find((b) => b.text.length < 80 && BOOKING_WORDS.test(b.text)) ?? words.find((l) => !isDirect(l.href));
  if (button) return { state: 'unclear', providers, detail: `The page has a "${button.text}" button, but one page load does not show whether it opens a booking function.` };
  if (chat) return { state: 'no', providers, detail: `No online booking found. The "${chat.text}" link opens ${isWhatsApp(chat.href) ? 'a WhatsApp chat' : chat.href.startsWith('tel:') ? 'a phone call' : 'an email'}.` };
  return { state: 'no', providers, detail: `No booking link, form or service found on the home page.${p.links.some((l) => isWhatsApp(l.href)) ? ' A WhatsApp link is present, which is a chat and not a booking system.' : ''}` };
}

const samePage = (href: string, pageUrl: string) => href.split('#')[0]!.replace(/\/$/, '') === pageUrl.split('#')[0]!.replace(/\/$/, '');

export function detectStore(p: Pick<PageFacts, 'links' | 'buttons'>, tech: string[]): FlowResult {
  const market = [...new Set(p.links.map((l) => named(MARKETPLACES, l.href)).filter((x) => !!x) as string[])];
  const platform = tech.filter((t) => STORE_PLATFORMS.includes(t));
  const cart = p.links.find((l) => !named(MARKETPLACES, l.href) && (/\/(cart|checkout|troli|basket)(\/|\?|$)|add-to-cart=/i.test(l.href) || (l.text.length < 60 && CART_WORDS.test(l.text) && !isDirect(l.href)))) ?? p.buttons.find((b) => b.text.length < 60 && CART_WORDS.test(b.text));
  if (cart) return { state: 'yes', providers: [...platform, ...market], detail: `The page has a cart or checkout${platform.length ? ` (${platform.join(', ')})` : ''}.` };
  if (market.length) return { state: 'no', providers: market, detail: `No cart on the website itself. It links to ${market.join(', ')}.` };
  const hint = p.links.find((l) => l.text.length < 60 && SHOP_WORDS.test(l.text) && !isDirect(l.href)) ?? p.buttons.find((b) => b.text.length < 60 && SHOP_WORDS.test(b.text));
  if (hint || platform.length) return { state: 'unclear', providers: platform, detail: hint ? `The page has a "${hint.text}" link, but no cart was seen on the home page.` : `The site runs ${platform.join(', ')}, but no cart was seen on the home page.` };
  return { state: 'no', providers: [], detail: 'No cart, checkout or online shop link found on the home page.' };
}

const count = (text: string, r: RegExp) => text.match(r)?.length ?? 0;
const SWITCH: [RegExp, string][] = [
  [/^(en|eng|english|bi|b\.i\.)$/i, 'en'], [/^(bm|ms|malay|melayu|bahasa( melayu| malaysia)?|b\.m\.)$/i, 'ms'], [/^(中文|华语|華語|简体(中文)?|繁體(中文)?|简|繁|chinese|cn|zh|mandarin)$/i, 'zh'], [/^(தமிழ்|tamil)$/i, 'ta']
];
/** Languages offered: used in the text, declared as alternates, or listed in a language switch. */
export function detectLanguages(p: Pick<PageFacts, 'text' | 'hreflang' | 'links' | 'buttons'>): string[] {
  const out = new Set<string>();
  const t = p.text;
  if (count(t, /[\u4e00-\u9fff]/g) > 40) out.add('zh');
  if (count(t, /[\u0b80-\u0bff]/g) > 40) out.add('ta');
  if (count(t, /\b(the|and|our|your|with|for|you|we|is|are)\b/gi) > 8) out.add('en');
  if (count(t, /\b(dan|yang|untuk|kami|anda|dengan|adalah|kepada|perkhidmatan|hubungi|di|ini)\b/gi) > 8) out.add('ms');
  for (const h of p.hreflang) if (['en', 'ms', 'zh', 'ta'].includes(h.slice(0, 2))) out.add(h.slice(0, 2));
  for (const x of [...p.links, ...p.buttons]) for (const [r, code] of SWITCH) if (r.test(x.text)) out.add(code);
  return ['en', 'ms', 'zh', 'ta'].filter((l) => out.has(l));
}

const uniq = (a: (string | null | undefined)[], n = 6) => [...new Set(a.filter((x): x is string => !!x))].slice(0, n);
const JUNK_MAIL = /@(example|domain|email|yourdomain|sentry|wixpress|company|test)\.|\.(png|jpe?g|webp|gif|svg)$|^(your|name|user|email)@/i;

/** Contacts the business itself publishes on the page, taken from links first and visible text second. */
export function detectContacts(p: Pick<PageFacts, 'links' | 'text' | 'whatsappRefs'>, country = 'MY'): Pick<Detected, 'phones' | 'emails' | 'whatsapp' | 'socials'> & { phoneLinks: number } {
  const tel = p.links.filter((l) => /^tel:/i.test(l.href)).map((l) => parsePhone(decode(l.href.slice(4)), country)?.display);
  let inText: string[] = [];
  try {
    inText = findPhoneNumbersInText(p.text, country as CountryCode)
      // "Invoice 100200300" is a valid number too. People write phone numbers with a leading 0, + or country code.
      .filter((m) => /^\(?(\+|0|60|1-?[38]00)/.test(p.text.slice(m.startsAt, m.endsAt)))
      .map((m) => parsePhone(m.number.number, country)!.display);
  } catch {
    // The library throws on some malformed input; links are still used.
  }
  const mail = p.links.filter((l) => /^mailto:/i.test(l.href)).map((l) => cleanEmail(decode(l.href.slice(7).split('?')[0]!)));
  const written = [...p.text.matchAll(/[\w.+-]{1,64}@[\w-]+(\.[\w-]+)+/g)].map((m) => cleanEmail(m[0].replace(/\.$/, '')));
  const socials = new Map<string, string>();
  for (const l of p.links) {
    const n = socialNetwork(l.href);
    // Share buttons point at the network, not at the business.
    if (n && !socials.has(n) && !/\/(sharer?|share|intent|dialog|plugins|watch|embed)([/.?]|$)/i.test(new URL(l.href).pathname) && new URL(l.href).pathname.length > 1) socials.set(n, l.href);
  }
  return {
    phones: uniq([...tel, ...inText]), phoneLinks: tel.filter(Boolean).length, emails: uniq([...mail, ...written].filter((e) => e && !JUNK_MAIL.test(e))),
    whatsapp: uniq([...p.links.filter((l) => isWhatsApp(l.href)).map((l) => whatsappUrl(l.href, country)), ...p.whatsappRefs.map((n) => whatsappUrl(`https://wa.me/${n}`, country))]),
    socials: [...socials].map(([network, url]) => ({ network, url }))
  };
}
const decode = (s: string) => {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
};

export const detectTech = (p: Pick<PageFacts, 'scripts' | 'frames' | 'generator' | 'jquery'>) => technologies([...p.scripts, ...p.frames], p.generator, p.jquery);

/** Up to `max` links worth testing: same site, ordinary pages, nothing that could change state or download a file. */
export function linksToCheck(links: LinkFact[], pageUrl: string, allowed: (path: string) => boolean, max = 12): string[] {
  const base = hostOf(pageUrl).replace(/^www\./, '');
  const out = new Set<string>();
  for (const l of links) {
    if (out.size >= max) break;
    if (!/^https?:/.test(l.href) || hostOf(l.href).replace(/^www\./, '') !== base) continue;
    const u = new URL(l.href);
    u.hash = '';
    if (u.search || /log-?(in|out)|sign-?(in|out|up)|cart|checkout|delete|unsubscribe|wp-admin|\.(pdf|zip|docx?|xlsx?|apk|exe|dmg|mp4)$/i.test(u.pathname) || samePage(u.href, pageUrl) || !allowed(u.pathname)) continue;
    out.add(u.href);
  }
  return [...out];
}
