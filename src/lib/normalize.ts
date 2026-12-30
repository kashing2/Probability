import { parsePhoneNumberFromString, type CountryCode } from 'libphonenumber-js';
import { getDomain, parse as parseHost } from 'tldts';

/** Company-form words that carry no identity: "Klinik ABC Sdn. Bhd." and "KLINIK ABC" are the same name. */
const FORMS = /\b(sdn\.? ?bhd|sendirian berhad|berhad|bhd|sdn|plt|llp|enterprise|enterprises|ent|ltd|limited|pte|inc|co|company|trading|holdings?|group|\(m\)|malaysia)\b/g;

export function normalizeName(name: string): string {
  const base = name
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/&/g, ' and ')
    .replace(/['’`]/g, '');
  const clean = (s: string) => s.replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  const stripped = clean(base.replace(/\(m\)/g, ' ').replace(FORMS, ' '));
  // A name made only of form words keeps them, otherwise it would normalise to nothing.
  return stripped || clean(base);
}

const HOSTED_PROFILES = [
  'facebook.com', 'fb.com', 'fb.me', 'instagram.com', 'tiktok.com', 'twitter.com', 'x.com', 'youtube.com', 'youtu.be', 'linkedin.com', 'xiaohongshu.com',
  'linktr.ee', 'wa.me', 'whatsapp.com', 'wasap.my', 'bit.ly', 'goo.gl', 'g.page', 'google.com', 'maps.app.goo.gl', 'foursquare.com', 'tripadvisor.com', 'tripadvisor.com.my',
  'foodpanda.my', 'grab.com', 'shopee.com.my', 'lazada.com.my', 'beacons.ai', 'linkin.bio', 'carrd.co', 'business.site', 'waze.com', 'booking.com', 'agoda.com', 'airbnb.com', 'mudah.my',
  't.me', 'threads.net', 'line.me', 'wechat.com', 'yellowpages.my', 'yelp.com'
];
const SOCIAL: [RegExp, string][] = [
  [/(^|\.)(facebook\.com|fb\.com|fb\.me)$/, 'facebook'], [/(^|\.)instagram\.com$/, 'instagram'], [/(^|\.)tiktok\.com$/, 'tiktok'],
  [/(^|\.)(twitter\.com|x\.com)$/, 'x'], [/(^|\.)(youtube\.com|youtu\.be)$/, 'youtube'], [/(^|\.)linkedin\.com$/, 'linkedin'], [/(^|\.)xiaohongshu\.com$/, 'xiaohongshu']
];

/** Returns a clean http(s) URL, or null when the text is not a usable public web address. */
export function cleanUrl(input: string | null | undefined): string | null {
  const t = input?.trim();
  if (!t || /\s/.test(t)) return null;
  let u: URL;
  try {
    u = new URL(/^[a-z][a-z0-9+.-]*:/i.test(t) && !/^[^/]+\.[a-z]+:\d+/i.test(t) ? t : `https://${t}`);
  } catch {
    return null;
  }
  if (!['http:', 'https:'].includes(u.protocol) || u.username || u.password) return null;
  if (!parseHost(u.hostname).domain) return null;
  u.hash = '';
  return u.toString();
}

/** The part of an address that belongs to one owner. On shared hosts such as blogspot.com that includes the name in front. */
export const domainOf = (url: string | null | undefined) => (url ? getDomain(url, { allowPrivateDomains: true }) : null);

/** True for a profile or listing on someone else's platform. Those are not the business's own website. */
export function isHostedProfile(url: string): boolean {
  let host: string;
  try {
    host = new URL(url).hostname.replace(/^www\./, '');
  } catch {
    return false;
  }
  return HOSTED_PROFILES.some((d) => host === d || host.endsWith(`.${d}`));
}

export function socialNetwork(url: string): string | null {
  try {
    const host = new URL(url).hostname;
    return SOCIAL.find(([r]) => r.test(host))?.[1] ?? null;
  } catch {
    return null;
  }
}

export interface PhoneInfo {
  e164: string;
  display: string;
  /** Only the number format. It does not show that the number uses WhatsApp. */
  mobile: boolean;
}
export function parsePhone(input: string | null | undefined, country = 'MY'): PhoneInfo | null {
  if (!input) return null;
  const p = parsePhoneNumberFromString(input, country as CountryCode);
  if (!p?.isPossible()) return null;
  const my = p.countryCallingCode === '60';
  return { e164: p.number, display: p.formatInternational(), mobile: my ? /^\+601/.test(p.number) : p.getType() === 'MOBILE' };
}

const EMAIL = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[a-z]{2,}$/i;
export const cleanEmail = (s: string | null | undefined) => {
  const t = s?.trim().replace(/^mailto:/i, '').toLowerCase();
  return t && EMAIL.test(t) && t.length <= 254 ? t : null;
};
const FREE_MAIL = /@(gmail|yahoo|hotmail|outlook|live|icloud|ymail|googlemail|msn|aol|proton|protonmail|qq|163|126)\./i;
export const isFreeMail = (e: string) => FREE_MAIL.test(e);
