import { describe, expect, it } from 'vitest';
import { FINDING_IDS, type Finding, type FindingId } from '@/lib/intel';
import { isChallenge, isLoginWall, parkedReason } from '@/server/analyzer/classify';
import { detectBooking, detectContacts, detectLanguages, detectStore, linksToCheck } from '@/server/analyzer/detect';
import { complete, copyrightYear, legacySigns, make } from '@/server/analyzer/findings';
import { candidateDomains, findWebsite, Inconclusive, matchSite, type SearchSubject } from '@/server/analyzer/find-website';
import { pickSite } from '@/server/analyzer/web-search';
import { parseRobots } from '@/server/analyzer/robots';
import { computeScores, digitalMaturity } from '@/server/analyzer/score';
import { CTA_WORDS } from '@/server/analyzer/vocab';
import { NetError } from '@/server/net/egress';

const link = (text: string, href: string) => ({ text, href, top: 10, visible: true });
const button = (text: string) => ({ text, top: 10, visible: true });
const page = 'https://klinik.com.my/';
const booking = (x: object) => detectBooking({ links: [], buttons: [], forms: [], frames: [], ...x }, page);
const form = (x: object) => ({ action: '', text: '', fields: 3, textarea: false, date: false, search: false, password: false, email: false, ...x });

describe('booking detection', () => {
  it('never counts WhatsApp, phone or email links as online booking', () => {
    for (const [t, h] of [['Book now', 'https://wa.me/60123456789'], ['Tempah sekarang', 'https://api.whatsapp.com/send?phone=60123456789'], ['立即预约', 'https://wasap.my/60123456789'], ['Make an appointment', 'tel:+6051234567'], ['Bookings', 'mailto:a@b.my']])
      expect(booking({ links: [link(t!, h!)] }).state, t).toBe('no');
    expect(booking({ links: [link('Book now', 'https://wa.me/60123456789')] }).detail).toContain('opens a WhatsApp chat');
    expect(booking({ links: [link('Chat', 'https://wa.me/60123456789')] }).detail).toContain('not a booking system');
  });
  it('recognises providers, booking pages and forms in three languages', () => {
    expect(booking({ links: [link('See times', 'https://calendly.com/klinik/visit')] }).providers).toEqual(['Calendly']);
    expect(booking({ frames: ['https://klinik.simplybook.asia/v2/'] }).providers).toEqual(['SimplyBook']);
    for (const t of ['Book an appointment', 'Reservations', 'Janji Temu', 'Tempahan', '在线预约', '訂位']) expect(booking({ links: [link(t, `${page}visit`)] }).state, t).toBe('yes');
    expect(booking({ forms: [form({ text: 'Buat temujanji Nama Tarikh', date: true })] }).state).toBe('yes');
  });
  it('does not guess about buttons it cannot follow, and ignores look-alike words', () => {
    expect(booking({ buttons: [button('Book now')] }).state).toBe('unclear');
    expect(booking({ links: [link('Book now', `${page}#contact`)] }).state).toBe('unclear');
    for (const t of ['Facebook', 'Bookkeeping services', 'Our e-book', 'Guestbook']) expect(booking({ links: [link(t, `${page}x`)] }).state, t).toBe('no');
  });
});

describe('store detection', () => {
  it('needs a cart, not only a marketplace link or a platform', () => {
    const store = (links: ReturnType<typeof link>[], tech: string[] = []) => detectStore({ links, buttons: [] }, tech).state;
    expect(store([link('', 'https://kedai.my/cart')], ['Shopify'])).toBe('yes');
    expect(store([link('Beli di Shopee', 'https://shopee.com.my/kedai')])).toBe('no');
    expect(store([link('Shop now', 'https://kedai.my/products')])).toBe('unclear');
    expect(store([], ['WooCommerce'])).toBe('unclear');
  });
});

describe('contacts', () => {
  it('reads published numbers and addresses and skips share links and placeholders', () => {
    const c = detectContacts({
      links: [link('Call', 'tel:05-255%201234'), link('Mail', 'mailto:Hello@Klinik.com.my?subject=x'), link('WA', 'https://api.whatsapp.com/send?phone=60123456789&text=hi'), link('f', 'https://www.facebook.com/sharer/sharer.php?u=x'), link('f', 'https://www.facebook.com/klinik')],
      text: 'Order 20231231 Invoice 100200300 Tel: 012-345 6789 you@example.com', whatsappRefs: []
    });
    expect(c.phones).toEqual(['+60 5 255 1234', '+60 12 345 6789']);
    expect(c.emails).toEqual(['hello@klinik.com.my']);
    expect(c.whatsapp).toEqual(['https://wa.me/60123456789']);
    expect(c.socials).toEqual([{ network: 'facebook', url: 'https://www.facebook.com/klinik' }]);
  });
  it('lists languages from text and from the language switch', () => {
    expect(detectLanguages({ text: 'We are the clinic for you and your family and we care for the teeth of our town with the best tools', hreflang: ['zh-Hans'], links: [link('BM', '/ms')], buttons: [] })).toEqual(['en', 'ms', 'zh']);
  });
});

const seen = (x: object) => ({ title: '', text: '', textLength: 0, scripts: [], frames: [], passwordFields: 0, navLinks: 0, links: [], ...x });
describe('pages that are not the website', () => {
  it('recognises robot checks but not a form protected by reCAPTCHA', () => {
    expect(isChallenge(seen({ title: 'Just a moment...', text: 'Checking your browser', textLength: 60, scripts: ['https://x.my/cdn-cgi/challenge-platform/h/b'] }), 403)).toBe(true);
    expect(isChallenge(seen({ textLength: 20, frames: ['https://geo.captcha-delivery.com/captcha/'] }), 200)).toBe(true);
    expect(isChallenge(seen({ title: 'Klinik Sinar', text: 'Contact us', textLength: 2400, navLinks: 6, scripts: ['https://www.google.com/recaptcha/api.js'] }), 200)).toBe(false);
    expect(isLoginWall(seen({ passwordFields: 1, textLength: 90 }), 200)).toBe(true);
    expect(isLoginWall(seen({ passwordFields: 1, textLength: 4000, navLinks: 8 }), 200)).toBe(false);
  });
  it('recognises parked, suspended and placeholder pages but not real ones that use the same words', () => {
    for (const text of ['klinik.my This domain is for sale! Buy this domain', 'This Account has been suspended.', 'Welcome to nginx!', 'Apache2 Ubuntu Default Page', 'Coming soon', '网站建设中']) expect(parkedReason(seen({ text, textLength: text.length })), text).toBeTruthy();
    expect(parkedReason(seen({ text: `Property agency. This house is for sale. ${'More text. '.repeat(200)} New launch coming soon`, textLength: 2300 }))).toBeNull();
    expect(parkedReason(seen({ title: 'Klinik Sinar', text: 'Dental care in Ipoh', textLength: 20 }))).toBeNull();
  });
});

describe('page rules', () => {
  it('reads the newest past copyright year', () => {
    expect(copyrightYear('© 2012-2019 Klinik. All rights reserved', 2026)).toBe(2019);
    expect(copyrightYear('Hak Cipta Terpelihara 2014', 2026)).toBe(2014);
    expect(copyrightYear('Copyright 2015 - Present', 2026)).toBe(2026);
    expect(copyrightYear('© 2099 X', 2026)).toBeNull();
    expect(copyrightYear('Since 1998, serving Ipoh', 2026)).toBeNull();
  });
  it('separates old technology from merely dated technology', () => {
    const legacy = { flash: 0, frameset: 0, fontTags: 0, marquee: 0, center: 0, tables: 0, nestedTables: 0, textInTables: 0 };
    expect(legacySigns({ legacy, jquery: '3.7.1', generator: 'WordPress 6.4', quirks: false, scripts: [] })).toEqual({ old: [], dated: [] });
    expect(legacySigns({ legacy, jquery: '1.4.2', generator: '', quirks: false, scripts: [] }).dated).toHaveLength(1);
    expect(legacySigns({ legacy: { ...legacy, fontTags: 9, nestedTables: 4, textInTables: 0.9 }, jquery: '', generator: 'Microsoft FrontPage 4.0', quirks: true, scripts: [] }).old).toHaveLength(3);
  });
  it('does not take a headline for a call to action', () => {
    for (const t of ['Your price. Your call.', 'Registered company', 'Contactless payment']) expect(CTA_WORDS.test(t), t).toBe(false);
    for (const t of ['Contact us', 'Call', 'WhatsApp', 'Get a quote', 'Hubungi Kami', '联系我们', 'Get early access']) expect(CTA_WORDS.test(t), t).toBe(true);
  });
  it('tests only harmless links on the same site', () => {
    const l = ['https://klinik.com.my/about', 'https://www.klinik.com.my/team#x', 'https://klinik.com.my/?add-to-cart=3', 'https://klinik.com.my/logout', 'https://klinik.com.my/a.pdf', 'https://other.my/', 'https://klinik.com.my/private/x', 'https://klinik.com.my/#top'].map((h) => link('x', h));
    expect(linksToCheck(l, page, (p) => !p.startsWith('/private'))).toEqual(['https://klinik.com.my/about', 'https://www.klinik.com.my/team']);
  });
});

describe('robots.txt', () => {
  it('prefers our own group, then the longest rule', () => {
    const r = parseRobots('User-agent: *\nDisallow: /\n\nUser-agent: KodeScout\nDisallow: /admin\nAllow: /admin/open$\nCrawl-delay: 5');
    expect([r.allowed('/'), r.allowed('/admin/x'), r.allowed('/admin/open'), r.crawlDelay]).toEqual([true, false, true, 5]);
    expect(parseRobots('User-agent: *\nDisallow: /').allowed('/')).toBe(false);
    expect(parseRobots('User-agent: *\nDisallow:').allowed('/')).toBe(true);
    expect(parseRobots('User-agent: Googlebot\nUser-agent: *\nDisallow: /*.php$').allowed('/a.php')).toBe(false);
  });
  it('is not slowed down by a hostile pattern', () => {
    const t = performance.now();
    parseRobots(`User-agent: *\nDisallow: /${'*a'.repeat(140)}b`).allowed(`/${'a'.repeat(2000)}`);
    expect(performance.now() - t).toBeLessThan(1500);
  });
});

describe('scores', () => {
  const fast = { lcp: 1000, fcp: 800, load: 1500, cls: 0, bytes: 500_000, axe: { critical: 0, serious: 0, moderate: 0, minor: 0 }, mobile: null };
  const none = { booking: false, store: false };
  const all = (status: Finding['status'], other: Partial<Record<FindingId, Finding['status']>> = {}) => FINDING_IDS.map((id) => make(id, other[id] ?? status, ''));
  it('gives 100 when everything passes and is repeatable', () => {
    const s = computeScores(all('pass'), fast, none);
    expect(s).toEqual({ mobile: 100, performance: 100, design: 100, accessibility: 100, seo: 100, conversion: 100, overall: 100 });
    expect(computeScores(all('pass'), fast, none)).toEqual(s);
  });
  it('reports null, not zero, when too little was measured', () => {
    const s = computeScores(complete([]), { lcp: null, fcp: null, load: null, cls: null, bytes: 0, axe: null, mobile: null }, none);
    expect(Object.values(s)).toEqual(Array(7).fill(null));
  });
  it('counts a missing booking function only for trades that take bookings', () => {
    const f = all('pass', { booking: 'fail' });
    expect(computeScores(f, fast, none).conversion).toBe(100);
    expect(computeScores(f, fast, { booking: true, store: false }).conversion).toBeLessThan(85);
  });
  it('caps the mobile score of a page without a viewport tag', () => {
    expect(computeScores(all('pass', { viewport_meta: 'fail' }), fast, none).mobile).toBe(30);
  });
  it('keeps maturity between 0 and 100 and rewards a better presence', () => {
    const need = { booking: true, store: false };
    const good = digitalMaturity(all('pass'), computeScores(all('pass'), fast, need), 3, 3, need);
    const bad = digitalMaturity(all('fail'), computeScores(all('fail'), { ...fast, lcp: 9000, load: 20_000, bytes: 2e7 }, need), 0, 1, need);
    expect(good).toBe(100);
    expect(bad).toBeGreaterThanOrEqual(25);
    expect(bad).toBeLessThan(45);
  });
});

describe('finding a website', () => {
  const b: SearchSubject = { name: 'Klinik Pergigian Sinar Ipoh Sdn Bhd', trading_name: null, email: 'info@sinardental.com.my', phone: '05-255 1234', city: 'Ipoh', postcode: '30000', country: 'MY' };
  const html = (title: string, body: string) => `<html><head><title>${title}</title></head><body><script>var x="Klinik Pergigian Sinar Ipoh"</script>${body}</body></html>`;
  const answer = (h: string) => async (url: string) => ({ url, status: 200, headers: new Headers(), body: Buffer.from(h), redirects: [], text: () => h });
  it('tries the email domain first and at most six addresses', () => {
    const c = candidateDomains(b);
    expect(c[0]).toEqual({ check: 'email_domain', domain: 'sinardental.com.my' });
    expect(c.map((x) => x.domain)).toContain('klinikpergigiansinar.com.my');
    expect(c.length).toBeLessThanOrEqual(6);
    expect(candidateDomains({ name: '牙科诊所', trading_name: null, email: 'x@gmail.com', city: null })).toEqual([]);
  });
  it('accepts a page only when something ties it to the same business', () => {
    expect(matchSite(b, html('Klinik Pergigian Sinar Ipoh', 'Tel 05-2551234'), 'name_domain').ok).toBe(true);
    expect(matchSite(b, html('Klinik Pergigian Sinar Ipoh', 'Jakarta'), 'name_domain').ok).toBe(true); // the title names the town
    expect(matchSite({ ...b, name: 'Klinik Sinar' }, html('Klinik Sinar', 'Dokter gigi di Jakarta'), 'name_domain').ok).toBe(false);
    expect(matchSite(b, html('Sunshine Dental', 'Tel 05-2551234'), 'name_domain').ok).toBe(false);
    expect(matchSite(b, html('klinikpergigiansinar.com is for sale', 'Klinik Pergigian Sinar Ipoh. Buy this domain'), 'name_domain').ok).toBe(false);
  });
  it('takes a search result as the website only when its own page proves it, and leaves doubt open', async () => {
    const hit = (url: string) => ({ url, title: 'Klinik Pergigian Sinar Ipoh', content: '' });
    const dental = html('Klinik Pergigian Sinar Ipoh', 'Tel 05-2551234');
    const pages: Record<string, string> = { 'https://www.sinar-gigi.my/': dental, 'https://directory.test/': html('Business directory', 'Find anything'), 'https://klinikpergigiansinaripoh.com/': html('Welcome', 'Coming') };
    const get = async (url: string) => { if (!pages[url]) throw new NetError('refused', 'refused'); return answer(pages[url]!)(url); };
    expect(await pickSite(b, [hit('https://www.facebook.com/sinar'), hit('https://directory.test/ipoh/klinik-sinar'), hit('https://www.sinar-gigi.my/hubungi')], get)).toBe('https://www.sinar-gigi.my/');
    // Listings only, one of which cannot be opened, and results about somebody else.
    expect(await pickSite(b, [hit('https://directory.test/ipoh/klinik-sinar'), hit('https://blocked.test/listing/9'), { url: 'https://other.test/', title: 'Other', content: 'x' }], get)).toBe(null);
    await expect(pickSite(b, [hit('https://klinikpergigiansinaripoh.com/')], get)).rejects.toThrow('may be the website');
    await expect(pickSite(b, [hit('https://blocked.test/')], get)).rejects.toThrow('may be the website');
    await expect(pickSite({ ...b, name: 'AB' }, [], get)).rejects.toThrow('too short');
  });
  it('stays unknown without a search service and says not found only after a search', async () => {
    const dead = async () => { throw new NetError('dns', 'does not resolve'); };
    expect((await findWebsite(b, { fetch: dead })).status).toBe('unknown');
    expect((await findWebsite(b, { fetch: answer(html('Other', 'x')) })).status).toBe('unknown');
    const search = (r: () => Promise<string | null>) => findWebsite(b, { fetch: dead, providers: [{ id: 'web', name: 'Test search', findWebsite: r }] });
    expect((await search(async () => null)).status).toBe('not_found');
    expect((await search(async () => { throw new Error('quota'); })).status).toBe('unknown');
    expect((await search(async () => { throw new Inconclusive('sinar.com.my may be it'); })).checks.at(-1)).toMatchObject({ result: 'error', detail: 'sinar.com.my may be it' });
    expect(await search(async () => 'https://sinar.com.my/')).toMatchObject({ status: 'found', url: 'https://sinar.com.my/' });
  });
});
