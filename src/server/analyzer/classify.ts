import type { PageFacts } from './types';

type Seen = Pick<PageFacts, 'title' | 'text' | 'textLength' | 'scripts' | 'frames' | 'passwordFields' | 'navLinks' | 'links'>;

const CHALLENGE_TEXT =
  /just a moment|attention required|checking (your|if the site) (browser|connection)|verify(ing)? (that )?you('re| are) (a )?(human|not a robot)|are you (a )?(human|robot)|enable javascript and cookies to continue|security check|unusual traffic|ddos protection|please complete the (captcha|security)|access (to this page has been )?denied|request unsuccessful\. incapsula|pardon our interruption|bot verification/i;
const CHALLENGE_ASSET = /\/cdn-cgi\/challenge-platform|challenges\.cloudflare\.com|captcha-delivery\.com|px-captcha|_incapsula_resource|sgcaptcha|hcaptcha\.com|recaptcha\/|awswaf\.com|kasada|geetest/i;

/**
 * True when the visitor is stopped by a robot check instead of seeing the site. A contact form protected by reCAPTCHA
 * is an ordinary page, so a widget alone never counts: the page must also be nearly empty or say what it wants.
 */
export function isChallenge(p: Seen, status: number | null): boolean {
  const said = CHALLENGE_TEXT.test(p.title) || (p.textLength < 1500 && CHALLENGE_TEXT.test(p.text));
  const widget = [...p.scripts, ...p.frames].some((u) => CHALLENGE_ASSET.test(u));
  const refused = status === 403 || status === 429 || status === 503;
  return (said && (widget || refused || p.navLinks < 3) && p.textLength < 3000) || (widget && p.textLength < 200 && p.navLinks < 2);
}

/** The home page asks for a password and shows nothing else. */
export const isLoginWall = (p: Seen, status: number | null) => status === 401 || (p.passwordFields > 0 && p.textLength < 600 && p.navLinks < 3);

const PARKED: [RegExp, string][] = [
  [/(this )?domain( name)? (is |may be )?(for sale|available for purchase)|buy this domain|make an offer on this domain|inquire about this domain|this premium domain/i, 'The page offers the domain name for sale.'],
  [/domain (is )?parked|parked (free|domain|page)|this domain (name )?(is|has been) (registered|parked)|courtesy of godaddy|related searches.{0,200}privacy policy/is, 'The page is a parking page from a domain company.'],
  [/account (has been )?suspended|this (site|website) (has been|is) suspended|bandwidth limit exceeded/i, 'The page says the hosting account is suspended.'],
  [/welcome to nginx|apache2? (ubuntu |debian |http server )?(default|test) page|^it works!?$|default web ?(site )?page|index of \/|cpanel.{0,60}default|iis windows server|plesk.{0,40}default|site (not published|not found|is not configured)|no website is configured/im, 'The page is a web server placeholder with no content.'],
  [/^(.{0,120})(coming soon|under construction|launching soon|akan datang|laman web dalam pembinaan|建设中|即将推出)/is, 'The page says the website is not ready yet.']
];
const PARKED_ASSET = /sedoparking|parkingcrew|bodis\.com|dan\.com\/|afternic|hugedomains|parklogic|above\.com\/|sedo\.com|parking\.godaddy|domainmarket|wsimg\.com\/parking/i;

/** Returns what the parked page says, or null for a real page. Long pages are never parked, whatever words they contain. */
export function parkedReason(p: Seen): string | null {
  if (p.textLength > 1500 || p.navLinks >= 5) return null;
  const text = `${p.title}\n${p.text}`;
  const hit = PARKED.find(([r]) => r.test(text));
  if (hit) return hit[1];
  const urls = [...p.scripts, ...p.frames, ...p.links.map((l) => l.href)];
  return p.textLength < 800 && urls.some((u) => PARKED_ASSET.test(u)) ? 'The page is a parking page from a domain company.' : null;
}
