import axe from 'axe-core';
import type { Browser, BrowserContext, Page } from 'playwright';
import type { AnalysisScores, Detected, Finding } from '@/lib/intel';
import { isHostedProfile } from '@/lib/normalize';
import { launchBrowser } from '../browser';
import { BOT_TOKEN, NetError, safeFetch, startEgress, userAgent, type Egress, type EgressOptions } from '../net/egress';
import { isChallenge, isLoginWall, parkedReason } from './classify';
import { detectBooking, detectContacts, detectLanguages, detectStore, detectTech, hostOf, linksToCheck } from './detect';
import { complete, make, pageFindings } from './findings';
import { collectFacts, collectMobile, observe, timings } from './page';
import { ALLOW_ALL, parseRobots, type Robots } from './robots';
import { computeScores, digitalMaturity } from './score';
import type { AxeSummary, Expectations, LinkCheck, Shot, SiteMetrics, SiteReport, ViewportMetrics } from './types';

export interface AnalyzeOptions {
  expects?: Expectations;
  country?: string;
  /** Awaited between steps. Throwing stops the run. */
  onProgress?: (message: string, done: number, total: number) => Promise<void> | void;
  /** For tests: fixture hosts and limits. */
  egress?: EgressOptions;
  now?: Date;
}

const BUDGET_MS = 60_000;
const FULL_PAGE_MAX = 6000;
const VIEWPORTS = {
  desktop: { width: 1440, height: 900, mobile: false, scale: 1 },
  tablet: { width: 820, height: 1180, mobile: true, scale: 1 },
  mobile: { width: 390, height: 844, mobile: true, scale: 2 }
} as const;
type ViewportName = keyof typeof VIEWPORTS;

const NO_SCORES: AnalysisScores = { mobile: null, performance: null, design: null, accessibility: null, seo: null, conversion: null, overall: null };
const NO_METRICS: SiteMetrics = { measured: 'lab', ttfb: null, fcp: null, lcp: null, load: null, cls: null, bytes: 0, requests: 0, mobile: null, axe: null, maturity: null, http_status: null };
const NOTHING: Detected = { technologies: [], phones: [], emails: [], whatsapp: [], socials: [], languages: [], booking: [], store: [] };

/** Gives up on a promise after `ms`. A page can block its own thread forever, and Playwright's evaluate has no limit. */
const within = <T>(p: Promise<T>, ms: number, what = 'The page did not respond in time.') => {
  let t: NodeJS.Timeout;
  return Promise.race([p, new Promise<never>((_, no) => (t = setTimeout(() => no(new NetError('timeout', what)), ms)))]).finally(() => clearTimeout(t));
};
/** PostgreSQL cannot store NUL or half a surrogate pair, and any page can contain them. */
const storable = <T>(v: T): T =>
  (typeof v === 'string' ? v.replace(/\u0000/g, '').toWellFormed() : Array.isArray(v) ? v.map(storable) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, storable(x)])) : v) as T;

/** Opens the address the way a browser's address bar does: the given one, then http, then with or without www. */
async function findOpening(url: string, egress: Egress): Promise<{ url: string; httpsProblem: string | null }> {
  const u = new URL(url);
  const alt = (f: (x: URL) => void) => {
    const x = new URL(u);
    f(x);
    return x.toString();
  };
  const tries = [url];
  if (u.protocol === 'https:') tries.push(alt((x) => (x.protocol = 'http:')));
  let first: NetError | null = null;
  const attempt = async (target: string) => {
    for (const method of ['HEAD', 'GET'] as const)
      try {
        return (await safeFetch(target, { method, egress, timeoutMs: 8000, maxBytes: 4e6 })).url;
      } catch (e) {
        const err = e as NetError;
        if (err.reason === 'too_large') return target; // it answers, the browser will judge it
        first ??= err;
        // Some servers never answer HEAD. Any other failure is final for this address.
        if (err.reason !== 'timeout' && err.reason !== 'refused') return null;
      }
    return null;
  };
  for (const target of tries) {
    const open = await attempt(target);
    if (open) return { url: open, httpsProblem: target !== url ? first!.message : null };
    if (['network', 'blocked', 'dns'].includes(first!.reason)) break;
  }
  if (first!.reason === 'dns') {
    const open = await attempt(alt((x) => (x.hostname = x.hostname.startsWith('www.') ? x.hostname.slice(4) : `www.${x.hostname}`)));
    if (open) return { url: open, httpsProblem: null };
  }
  throw first;
}

/** What a failure to load means for the business record. A block on our side must never count against the website. */
function statusFor(e: NetError): { status: SiteReport['status']; explanation: string } {
  switch (e.reason) {
    case 'network':
      return { status: 'unknown', explanation: `${e.message} This says nothing about the website itself. Open it in your own browser to check.` };
    case 'invalid':
      return { status: 'unknown', explanation: e.message };
    case 'blocked':
      return { status: 'inaccessible', explanation: `The address was not opened. ${e.message}` };
    default:
      return { status: 'unavailable', explanation: e.message };
  }
}

type Rest = Partial<Omit<SiteReport, 'status' | 'explanation' | 'findings'>> & { findings?: Finding[] };
function report(status: SiteReport['status'], explanation: string, { shots = [], findings, ...rest }: Rest = {}): SiteReport {
  const found = findings ?? [make('reachable', status === 'unknown' ? 'unknown' : 'fail', explanation, status === 'unknown' ? null : false)];
  const all = complete(found, 'Not checked, because the page could not be tested.');
  return { ...storable({ finalUrl: null, title: null, scores: NO_SCORES, metrics: NO_METRICS, detected: NOTHING, maturity: null, blockedHosts: [], ...rest, status, explanation, findings: all }), shots };
}

interface Visit { page: Page; ctx: BrowserContext; status: number | null; metrics: ViewportMetrics }

/** One ordinary page view at one screen size. Nothing is clicked, typed or accepted. */
async function visit(browser: Browser, name: ViewportName, url: string, egress: Egress, left: (max: number) => number): Promise<Visit> {
  const v = VIEWPORTS[name];
  const ctx = await browser.newContext({
    viewport: { width: v.width, height: v.height }, screen: { width: v.width, height: v.height }, deviceScaleFactor: v.scale, isMobile: v.mobile, hasTouch: v.mobile,
    userAgent: v.mobile ? `Mozilla/5.0 (Linux; Android 14; ${name === 'mobile' ? 'Pixel 8' : 'SM-X710'}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${browser.version().split('.')[0]}.0.0.0 ${name === 'mobile' ? 'Mobile ' : ''}Safari/537.36 ${BOT_TOKEN}/1.0` : userAgent(browser.version().split('.')[0]),
    locale: 'en-MY', timezoneId: 'Asia/Kuala_Lumpur', serviceWorkers: 'block', acceptDownloads: false, permissions: []
  });
  const page = await ctx.newPage();
  ctx.on('page', (p) => void p.close().catch(() => {}));
  page.on('dialog', (d) => void d.dismiss().catch(() => {}));
  let host = hostOf(url);
  page.on('request', (r) => {
    if (r.isNavigationRequest() && r.frame() === page.mainFrame()) host = hostOf(r.url()) || host;
  });
  const bytes = new Map<string, number>();
  const cdp = await ctx.newCDPSession(page);
  await cdp.send('Network.enable');
  cdp.on('Network.requestWillBeSent', (e) => /^https?:/.test(e.request.url) && bytes.set(e.requestId, bytes.get(e.requestId) ?? 0));
  cdp.on('Network.dataReceived', (e) => bytes.has(e.requestId) && bytes.set(e.requestId, bytes.get(e.requestId)! + e.encodedDataLength));
  cdp.on('Network.loadingFinished', (e) => bytes.has(e.requestId) && bytes.set(e.requestId, Math.max(e.encodedDataLength, bytes.get(e.requestId)!)));
  await page.addInitScript(observe);
  try {
    const res = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: left(22_000) });
    // Our own guard answers plain HTTP requests with this header. A website sending it changes nothing, because the guard has no matching failure.
    if (res?.headers()['x-scout-egress'] && egress.failure(host)) throw egress.failure(host)!;
    await page.waitForLoadState('load', { timeout: left(10_000) }).catch(() => {});
    await page.waitForLoadState('networkidle', { timeout: left(3000) }).catch(() => {});
    await page.waitForTimeout(700);
    const t = await within(page.evaluate(timings), left(5000));
    return { page, ctx, status: res?.status() ?? null, metrics: { ...t, bytes: [...bytes.values()].reduce((a, b) => a + b, 0), requests: bytes.size } };
  } catch (e) {
    await ctx.close().catch(() => {});
    if (e instanceof NetError) throw e;
    const m = e instanceof Error ? e.message : '';
    if (/ERR_CERT|ERR_SSL|ERR_BAD_SSL/.test(m)) throw new NetError('tls', `${host} has a security certificate problem, so browsers warn visitors before opening it.`);
    if (/Download is starting|ERR_ABORTED/.test(m)) throw new NetError('invalid', 'The address opens a file instead of a web page.');
    if (/ERR_TOO_MANY_REDIRECTS/.test(m)) throw new NetError('redirects', `${host} redirects in a loop.`);
    if (egress.failure(host)) throw egress.failure(host)!;
    if (/Timeout \d+ms exceeded|ERR_TIMED_OUT/.test(m)) throw new NetError('timeout', `${host} did not load within 22 seconds.`);
    if (/net::ERR_/.test(m)) throw new NetError('refused', `${host} could not be opened (${/net::(ERR_\w+)/.exec(m)![1]}).`);
    throw e;
  }
}

async function shoot(page: Page, label: Shot['label'], left: (max: number) => number): Promise<Shot | null> {
  const full = label.endsWith('-full');
  const view = page.viewportSize()!;
  try {
    let height: number = view.height;
    if (full) {
      // Scroll once so lazy images load, then go back to the top.
      height = await within(page.evaluate(async (max) => {
        const end = Math.min(document.documentElement.scrollHeight, max);
        for (let y = 0; y < end; y += innerHeight * 0.8) {
          scrollTo(0, y);
          await new Promise((r) => setTimeout(r, 90));
        }
        scrollTo(0, 0);
        await new Promise((r) => setTimeout(r, 600));
        return Math.min(Math.max(document.documentElement.scrollHeight, innerHeight), max);
      }, FULL_PAGE_MAX), left(8000));
    }
    const data = await page.screenshot({ type: 'jpeg', quality: 80, timeout: left(10_000), animations: full ? 'disabled' : 'allow', scale: full ? 'css' : 'device', ...(full ? { fullPage: true, clip: { x: 0, y: 0, width: view.width, height } } : {}) });
    const k = full ? 1 : label === 'mobile' ? VIEWPORTS.mobile.scale : 1;
    return { label, data, width: view.width * k, height: Math.round(height * k) };
  } catch {
    return null; // A missing picture must not lose the measurements.
  }
}

async function runAxe(page: Page, ms: number): Promise<{ summary: AxeSummary; impact: NonNullable<SiteMetrics['axe']> } | null> {
  try {
    await page.evaluate(axe.source);
    const v = await within(page.evaluate(async () => {
      const r = await (window as unknown as { axe: typeof import('axe-core') }).axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'], resultTypes: ['violations'], iframes: false });
      return r.violations.map((x) => ({ id: String(x.id), impact: String(x.impact ?? 'minor'), help: String(x.help).slice(0, 160), nodes: x.nodes.length }));
    }), ms);
    const impact = { critical: 0, serious: 0, moderate: 0, minor: 0 };
    for (const r of v) if (r.impact in impact) impact[r.impact as keyof typeof impact]++;
    // Contrast and image descriptions have findings of their own.
    return { summary: { contrast: v.find((r) => r.id === 'color-contrast')?.nodes ?? 0, rules: v.filter((r) => r.id !== 'color-contrast' && r.id !== 'image-alt') }, impact };
  } catch {
    return null;
  }
}

async function checkLinks(urls: string[], egress: Egress, left: (max: number) => number): Promise<LinkCheck> {
  const out: LinkCheck = { checked: 0, broken: [] };
  const queue = [...urls];
  await Promise.all(Array.from({ length: 3 }, async () => {
    for (let url = queue.shift(); url && left(1e6) > 3000; url = queue.shift())
      try {
        let r = await safeFetch(url, { method: 'HEAD', egress, timeoutMs: left(6000) });
        // Some servers answer HEAD wrongly, so a failure only counts when GET agrees.
        if (r.status >= 400) r = await safeFetch(url, { egress, timeoutMs: left(6000), maxBytes: 3e6 });
        out.checked++;
        if (r.status === 404 || r.status === 410 || r.status >= 500) out.broken.push({ url, status: r.status });
      } catch {
        // Our own time or network limit. Neither proves that the link is broken.
      }
  }));
  return out;
}

/** Tests the public home page at three screen sizes and reports what was seen. Never throws for a problem of the website. */
export async function analyzeSite(url: string, o: AnalyzeOptions = {}): Promise<SiteReport> {
  const expects = o.expects ?? { booking: false, store: false };
  const deadline = Date.now() + BUDGET_MS;
  const left = (max: number) => Math.max(800, Math.min(max, deadline - Date.now()));
  const progress = (m: string, n: number) => o.onProgress?.(m, n, 6);
  const egress = await startEgress(o.egress);
  let browser: Browser | undefined;
  try {
    await progress('Looking up the address', 0);
    const open = await findOpening(url, egress).catch((e) => e as NetError);
    if (open instanceof Error) {
      if (!(open instanceof NetError)) throw open;
      const s = statusFor(open);
      const extra = open.reason === 'tls' ? [make('reachable', 'fail', s.explanation, false), make('https', 'fail', s.explanation, false)] : undefined;
      return report(s.status, s.explanation, { findings: extra, blockedHosts: egress.blocked() });
    }
    if (isHostedProfile(open.url)) return report('unknown', `The address forwards to ${hostOf(open.url)}, which is a profile on another platform and not a website of its own.`, { finalUrl: open.url });

    await progress('Reading robots.txt', 1);
    let robots: Robots = ALLOW_ALL;
    const r = await safeFetch(new URL('/robots.txt', open.url).toString(), { egress, timeoutMs: 7000, maxBytes: 600_000 }).catch(() => null);
    if (r?.status === 200 && !/^\s*</.test(r.text())) robots = parseRobots(r.text());
    if (!robots.allowed(new URL(open.url).pathname)) return report('inaccessible', 'The website asks automated visitors not to open this page (robots.txt), so it was not tested.', { finalUrl: open.url });

    browser = await launchBrowser({
      // Loopback goes through the guard as well, which refuses it.
      proxy: { server: egress.url, bypass: '<-loopback>' },
      // Nothing may leave except through the proxy: no local name lookups, no UDP.
      args: ['--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1', '--disable-quic', '--force-webrtc-ip-handling-policy=disable_non_proxied_udp', '--webrtc-ip-handling-policy=disable_non_proxied_udp', '--dns-prefetch-disable']
    });
    await progress('Opening the page on a desktop screen', 2);
    let d: Visit;
    try {
      d = await visit(browser, 'desktop', open.url, egress, left);
    } catch (e) {
      if (!(e instanceof NetError)) throw e;
      const s = statusFor(e);
      return report(s.status, s.explanation, { finalUrl: open.url, blockedHosts: egress.blocked() });
    }
    const facts = storable(await within(d.page.evaluate(collectFacts), left(10_000)).catch(async (e) => {
      if (e instanceof NetError) throw e;
      // A page that forwards itself while being read gets one more try.
      await d.page.waitForLoadState('load', { timeout: left(5000) }).catch(() => {});
      return within(d.page.evaluate(collectFacts), left(10_000));
    }));
    const finalUrl = d.page.url();
    const metrics: SiteMetrics = { ...NO_METRICS, ...d.metrics, http_status: d.status };
    const first = await shoot(d.page, 'desktop', left);
    const shots = first ? [first] : [];
    const seen = { finalUrl, title: facts.title || null, metrics, shots, blockedHosts: egress.blocked() };
    if (isHostedProfile(finalUrl)) return report('unknown', `The address forwards to ${hostOf(finalUrl)}, which is a profile on another platform and not a website of its own.`, seen);
    if (isChallenge(facts, d.status)) return report('inaccessible', 'The website shows a robot check or security page to automated visitors. The test stopped there. Open it in your own browser to see it.', seen);
    if (isLoginWall(facts, d.status)) return report('inaccessible', 'The home page asks for a login before showing anything. The test stopped there.', seen);
    if (d.status !== null && d.status >= 400) {
      const refused = [402, 403, 407, 429, 451].includes(d.status);
      return report(refused ? 'inaccessible' : 'unavailable', refused ? `The website refused the visit (HTTP ${d.status}). It may still open for ordinary visitors.` : `The home page answered with an error (HTTP ${d.status}).`, seen);
    }
    const parked = parkedReason(facts);
    if (parked) return report('unavailable', parked, { ...seen, findings: [make('reachable', 'pass', `The address answered${d.status ? ` (HTTP ${d.status})` : ''}.`, true), make('https', finalUrl.startsWith('https:') ? 'pass' : 'fail', finalUrl.startsWith('https:') ? 'The page is served over HTTPS.' : 'The page is served without encryption (HTTP).'), make('parked', 'fail', parked, true)] });

    await progress('Testing accessibility', 3);
    const a11y = await runAxe(d.page, left(12_000));
    metrics.axe = a11y?.impact ?? null;
    const push = (s: Shot | null) => s && shots.push(s);
    push(await shoot(d.page, 'desktop-full', left));
    await d.ctx.close();

    await progress('Opening the page on a phone and a tablet', 4);
    const targets = robots.crawlDelay > 1 ? [] : linksToCheck(facts.links, finalUrl, robots.allowed);
    const small = async (name: 'tablet' | 'mobile') => {
      const v = await visit(browser!, name, finalUrl, egress, left);
      try {
        if (name === 'mobile') metrics.mobile = v.metrics;
        push(await shoot(v.page, name, left));
        const m = name === 'mobile' ? await within(v.page.evaluate(collectMobile), left(8000)).catch(() => null) : null;
        if (name === 'mobile') push(await shoot(v.page, 'mobile-full', left));
        return m;
      } finally {
        await v.ctx.close().catch(() => {});
      }
    };
    const net = (e: unknown) => {
      if (!(e instanceof NetError)) throw e;
      return null; // The phone view failed after the desktop view worked: its checks stay "unknown".
    };
    const [mobile, , links] = await Promise.all([small('mobile').catch(net), small('tablet').catch(net), checkLinks(targets, egress, left)]);

    await progress('Writing the report', 5);
    let httpsProblem = open.httpsProblem;
    if (!httpsProblem && finalUrl.startsWith('http:')) {
      const secure = await safeFetch(finalUrl.replace(/^http:/, 'https:'), { method: 'HEAD', egress, timeoutMs: left(6000) }).catch(() => null);
      if (secure && secure.status < 400) httpsProblem = 'a secure version answers, but this address does not forward to it.';
    }
    const technologies = detectTech(facts);
    const contacts = detectContacts(facts, o.country);
    const booking = detectBooking(facts, finalUrl);
    const store = detectStore(facts, technologies);
    const languages = detectLanguages(facts);
    const findings = complete(pageFindings({
      facts, finalUrl, httpStatus: d.status, httpsProblem, metrics, mobile, axe: a11y?.summary ?? null, contacts, booking, store, languages, expects,
      links: targets.length && !links.checked ? null : links, linksSkipped: robots.crawlDelay > 1 ? undefined : 'The links could not be tested in time.',
      currentYear: (o.now ?? new Date()).getFullYear(), fold: VIEWPORTS.desktop.height
    }));
    const scores = computeScores(findings, metrics, expects);
    const maturity = digitalMaturity(findings, scores, contacts.socials.length, languages.length, expects);
    metrics.maturity = maturity;
    const detected: Detected = { technologies, phones: contacts.phones, emails: contacts.emails, whatsapp: contacts.whatsapp, socials: contacts.socials, languages, booking: booking.providers.length || booking.state !== 'yes' ? booking.providers : ['Own page or form'], store: store.providers.length || store.state !== 'yes' ? store.providers : ['Own cart'] };
    return report('verified', `The website opened normally${finalUrl !== url ? ` at ${finalUrl}` : ''}.`, { ...seen, findings, scores, maturity, detected, shots, metrics, blockedHosts: egress.blocked() });
  } catch (e) {
    // The page stopped responding: that is a fact about the website, not a fault of this program.
    if (e instanceof NetError) return report(statusFor(e).status, e.message, { blockedHosts: egress.blocked() });
    throw e;
  } finally {
    await browser?.close().catch(() => {});
    await egress.close();
  }
}
