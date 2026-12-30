import { FINDING_IDS, type Area, type Detected, type Finding, type FindingId } from '@/lib/intel';
import type { FlowResult } from './detect';
import type { AxeSummary, Expectations, LinkCheck, MobileFacts, PageFacts, ViewportMetrics } from './types';
import { CONTACT_PAGE, CTA_WORDS, BOOKING_WORDS } from './vocab';

type Status = Finding['status'];
const DEF: Record<FindingId, [Area, string]> = {
  reachable: ['availability', 'Page opens'], https: ['availability', 'Secure connection'], parked: ['availability', 'Real website'], broken_links: ['availability', 'Working links'],
  viewport_meta: ['mobile', 'Mobile viewport'], mobile_overflow: ['mobile', 'Fits the phone screen'], tap_targets: ['mobile', 'Button size on phones'], text_size: ['mobile', 'Text size on phones'],
  load_time: ['performance', 'Loading time'], page_weight: ['performance', 'Page size'], layout_shift: ['performance', 'Layout stability'],
  title: ['seo', 'Page title'], meta_description: ['seo', 'Search description'], h1: ['seo', 'Main heading'], og_tags: ['seo', 'Link preview'], lang: ['seo', 'Declared language'], structured_data: ['seo', 'Structured data'],
  navigation: ['design', 'Navigation'], copyright_year: ['design', 'Copyright year'], legacy_tech: ['design', 'Page technology'], font_count: ['design', 'Font consistency'],
  phone_visible: ['conversion', 'Phone number'], email_visible: ['conversion', 'Email address'], whatsapp_link: ['conversion', 'WhatsApp link'], contact_form: ['conversion', 'Enquiry form'], cta_clear: ['conversion', 'Clear next step'],
  booking: ['conversion', 'Online booking'], online_store: ['conversion', 'Online store'],
  images_alt: ['accessibility', 'Image descriptions'], contrast: ['accessibility', 'Text contrast'], a11y: ['accessibility', 'Accessibility rules'], languages: ['content', 'Languages']
};
export const make = (id: FindingId, status: Status, detail: string, value?: Finding['value']): Finding => ({ id, area: DEF[id][0], title: DEF[id][1], status, detail, value: value ?? null });

/** One entry per published id, in a fixed order. Anything not measured says why. */
export function complete(found: Finding[], why = 'This check did not run.'): Finding[] {
  const by = new Map(found.map((f) => [f.id, f]));
  return FINDING_IDS.map((id) => by.get(id) ?? make(id, 'unknown', why));
}

const quote = (t: string) => `"${t.slice(0, 90).replace(/[.\s]+$/, '')}"`;
const secs = (ms: number) => `${(ms / 1000).toFixed(1)} s`;
const size = (b: number) => (b >= 1e6 ? `${(b / 1e6).toFixed(1)} MB` : `${Math.round(b / 1000)} KB`);
const pct = (a: number, b: number) => Math.round((a / b) * 100);
const step = (v: number, ok: number, poor: number): Status => (v <= ok ? 'pass' : v <= poor ? 'warn' : 'fail');
const s = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;

/** Newest copyright year in the text, ignoring years that have not happened yet. */
export function copyrightYear(text: string, currentYear: number): number | null {
  const years = [...text.matchAll(/(?:©|\(c\)|copyright|hak ?cipta|版权所有|版權所有)[^\n]{0,60}/gi)].flatMap((m) => {
    if (/\b(present|kini|now)\b/i.test(m[0])) return [currentYear];
    return [...m[0].matchAll(/\b(19[89]\d|20\d\d)\b/g)].map((y) => Number(y[1]));
  });
  const valid = years.filter((y) => y <= currentYear);
  return valid.length ? Math.max(...valid) : null;
}

/** Signs of an old build that anyone can see in the public HTML. `old` items alone justify a fail. */
export function legacySigns(p: Pick<PageFacts, 'legacy' | 'jquery' | 'generator' | 'quirks' | 'scripts'>): { old: string[]; dated: string[] } {
  const { legacy: l } = p;
  const old: string[] = [], dated: string[] = [];
  if (l.flash) old.push('Flash content, which no current browser plays');
  if (l.frameset) old.push('a frameset');
  if (l.nestedTables >= 2 && l.textInTables > 0.5) old.push('tables used for page layout');
  if (l.fontTags >= 3) old.push(`${l.fontTags} font tags`);
  if (l.marquee) old.push('scrolling marquee text');
  if (/frontpage|dreamweaver|microsoft word|publisher|joomla!? 1\.|wordpress [1-4]\./i.test(p.generator)) old.push(`built with ${p.generator.slice(0, 40)}`);
  const jq = /^(\d+)\.(\d+)/.exec(p.jquery);
  if (jq && Number(jq[1]) < 3) dated.push(`jQuery ${p.jquery}, a version line that no longer gets updates`);
  if (p.quirks) dated.push('no modern document type, so browsers use their compatibility mode');
  if (l.center >= 2) dated.push('center tags');
  if (p.scripts.some((x) => /bootstrap[/@.-]?v?[23]\./i.test(x))) dated.push('Bootstrap 2 or 3');
  return { old, dated };
}

export interface FindingInput {
  facts: PageFacts;
  finalUrl: string;
  httpStatus: number | null;
  /** Set when https was tried first and failed. */
  httpsProblem?: string | null;
  metrics: ViewportMetrics;
  mobile: MobileFacts | null;
  axe: AxeSummary | null;
  links: LinkCheck | null;
  linksSkipped?: string;
  contacts: Pick<Detected, 'phones' | 'emails' | 'whatsapp'> & { phoneLinks: number };
  booking: FlowResult;
  store: FlowResult;
  languages: string[];
  expects: Expectations;
  currentYear: number;
  /** Height of the first screen in the desktop test. */
  fold: number;
}

export function pageFindings(i: FindingInput): Finding[] {
  const { facts: p, mobile: m, metrics: t } = i;
  const out: Finding[] = [];
  const add = (...a: Parameters<typeof make>) => out.push(make(...a));

  add('reachable', 'pass', `The home page opened${i.httpStatus ? ` (HTTP ${i.httpStatus})` : ''}.`, true);
  if (i.finalUrl.startsWith('https:')) add('https', 'pass', 'The page is served over HTTPS.', true);
  else add('https', 'fail', i.httpsProblem ? `The page only opened without encryption. HTTPS: ${i.httpsProblem}` : 'The page is served without encryption (HTTP). Browsers mark it "Not secure".', false);
  add('parked', 'pass', 'The page has its own content.', false);
  if (!i.links) add('broken_links', 'unknown', i.linksSkipped ?? 'Links were not tested.');
  else if (!i.links.checked) add('broken_links', 'info', 'The home page has no links to other pages of the site.', 0);
  else {
    const b = i.links.broken;
    add('broken_links', !b.length ? 'pass' : b.length === 1 ? 'warn' : 'fail', b.length ? `${b.length} of ${s(i.links.checked, 'tested link')} did not work: ${b.slice(0, 3).map((x) => `${new URL(x.url).pathname} (HTTP ${x.status})`).join(', ')}.` : `${s(i.links.checked, 'link')} from the home page tested, all worked.`, b.length);
  }

  /* mobile */
  if (!p.viewport) add('viewport_meta', 'fail', 'The page has no mobile viewport tag, so phones show a shrunken desktop page.', false);
  else if (!/width\s*=\s*device-width/i.test(p.viewport)) add('viewport_meta', 'warn', `The viewport tag does not use the device width (${p.viewport.slice(0, 80)}).`, false);
  else add('viewport_meta', 'pass', 'The page adapts its width to the device.', true);
  if (m) {
    if (m.layoutWidth > 480) add('mobile_overflow', 'fail', `On a 390 px wide phone the page is laid out ${m.layoutWidth} px wide and shrunk to fit.`, m.layoutWidth);
    else add('mobile_overflow', m.sideScroll <= 4 ? 'pass' : m.sideScroll <= 24 ? 'warn' : 'fail', m.sideScroll <= 4 ? 'The page fits a 390 px wide phone without sideways scrolling.' : `The page is ${m.sideScroll} px wider than a 390 px phone, so it scrolls sideways.`, m.sideScroll);
    const { total, small } = m.targets;
    if (total) add('tap_targets', step(small / total, 0.1, 0.3), small ? `${small} of ${s(total, 'button or link', 'buttons and links')} show smaller than 24 by 24 px on a phone.` : `All ${total} buttons and links are at least 24 by 24 px on a phone.`, small);
    else add('tap_targets', 'info', 'The page has no buttons or links to measure on a phone.');
    if (m.textChars > 50) add('text_size', step(m.smallTextChars / m.textChars, 0.15, 0.4), `${pct(m.smallTextChars, m.textChars)}% of the text shows smaller than 12 px on a phone.`, pct(m.smallTextChars, m.textChars));
    else add('text_size', 'info', 'The page has almost no text to measure.');
  }

  /* performance */
  const main = t.lcp ?? t.fcp;
  if (main !== null) add('load_time', step(main, 2500, 4000), `The main content appeared after ${secs(main)}${t.load ? ` and the page finished loading after ${secs(t.load)}` : ''}. Measured once on a desktop screen from this server.`, Math.round(main));
  else if (t.load !== null) add('load_time', step(t.load, 3000, 6000), `The page finished loading after ${secs(t.load)}. Measured once on a desktop screen from this server.`, Math.round(t.load));
  else add('load_time', 'unknown', 'The page did not finish loading within the test time.');
  add('page_weight', step(t.bytes, 2e6, 5e6), `The page transferred ${size(t.bytes)} in ${s(t.requests, 'request')}.`, t.bytes);
  if (t.cls !== null) add('layout_shift', step(t.cls, 0.1, 0.25), t.cls <= 0.1 ? `The layout stays in place while loading (shift score ${t.cls.toFixed(2)}).` : `Content moves while the page loads (shift score ${t.cls.toFixed(2)}, good is 0.10 or less).`, Math.round(t.cls * 1000) / 1000);

  /* seo */
  add('title', !p.title ? 'fail' : p.title.length < 10 || p.title.length > 70 ? 'warn' : 'pass', p.title ? `The page title is ${p.title.length} characters long: ${quote(p.title)}.` : 'The page has no title.', p.title.length);
  add('meta_description', !p.description ? 'fail' : p.description.length < 50 || p.description.length > 170 ? 'warn' : 'pass', p.description ? `The search description is ${p.description.length} characters long. Search results show about 50 to 160.` : 'The page has no description for search results.', p.description.length);
  add('h1', p.h1.length === 1 ? 'pass' : p.h1.length ? 'warn' : 'fail', p.h1.length === 1 ? `The page has one main heading: ${quote(p.h1[0]!)}.` : p.h1.length ? `The page has ${p.h1.length} main headings. One is recommended.` : 'The page has no main heading (H1).', p.h1.length);
  add('og_tags', p.og.length === 3 ? 'pass' : p.og.length ? 'warn' : 'fail', p.og.length === 3 ? 'Shared links show a title, description and image.' : p.og.length ? `Shared links are missing: ${['title', 'description', 'image'].filter((k) => !p.og.includes(`og:${k}`)).join(', ')}.` : 'Links shared on WhatsApp or Facebook have no prepared title, description or image.', p.og.length);
  add('lang', p.lang ? 'pass' : 'warn', p.lang ? `The page declares its language (${p.lang}).` : 'The page does not declare its language.', p.lang || null);
  add('structured_data', p.jsonLd.length ? 'pass' : 'warn', p.jsonLd.length ? `The page describes itself to search engines as: ${p.jsonLd.slice(0, 5).join(', ')}.` : 'No structured business data for search engines was found.', p.jsonLd.length);

  /* design */
  add('navigation', p.navLinks >= 3 ? 'pass' : 'warn', p.navLinks >= 3 ? `The page has a menu with ${p.navLinks} links.` : p.navLinks ? `The menu has only ${s(p.navLinks, 'link')}.` : 'No navigation menu was found.', p.navLinks);
  const year = copyrightYear(p.text, i.currentYear);
  if (year === null) add('copyright_year', 'info', 'The page shows no copyright year.');
  else add('copyright_year', step(i.currentYear - year, 1, 3), i.currentYear - year <= 1 ? `The copyright notice shows ${year}.` : `The copyright notice shows ${year}, ${i.currentYear - year} years ago.`, year);
  const signs = legacySigns(p);
  const list = [...signs.old, ...signs.dated];
  add('legacy_tech', signs.old.length ? 'fail' : signs.dated.length >= 2 ? 'fail' : list.length ? 'warn' : 'pass', list.length ? `The public page source shows ${list.slice(0, 4).join('; ')}.` : 'No outdated page technology was found in the public source.', list.length);
  if (p.fonts.length) add('font_count', step(p.fonts.length, 3, 5), `The page uses ${s(p.fonts.length, 'font family', 'font families')}: ${p.fonts.slice(0, 6).join(', ')}.`, p.fonts.length);
  else add('font_count', 'info', 'No text was found to judge fonts.');

  /* conversion */
  const contactPage = p.links.find((l) => CONTACT_PAGE.test(l.text) && /^https?:/.test(l.href) && l.href.split('#')[0] !== i.finalUrl.split('#')[0]);
  // Only the home page is opened, so something that may be on the contact page is not reported as missing.
  const elsewhere = contactPage ? ` It links to a page called "${contactPage.text}", which was not opened.` : '';
  const c = i.contacts;
  if (c.phones.length) add('phone_visible', c.phoneLinks ? 'pass' : 'warn', c.phoneLinks ? `A phone number can be tapped to call (${c.phones[0]}).` : `A phone number is shown (${c.phones[0]}) but it is not a tap-to-call link.`, c.phones[0]);
  else add('phone_visible', contactPage ? 'info' : 'fail', `No phone number was found on the home page.${elsewhere}`, null);
  if (c.emails.length) add('email_visible', 'pass', `An email address is published (${c.emails[0]}).`, c.emails[0]);
  else add('email_visible', contactPage ? 'info' : 'warn', `No email address was found on the home page.${elsewhere}`, null);
  add('whatsapp_link', c.whatsapp.length ? 'pass' : 'warn', c.whatsapp.length ? 'Visitors can start a WhatsApp chat from the page.' : 'No WhatsApp link was found on the home page.', c.whatsapp[0] ?? null);
  const form = p.forms.find((f) => !f.search && !f.password && (f.textarea || f.fields >= 3 || (f.fields >= 2 && f.email)));
  if (form) add('contact_form', 'pass', `The home page has a form with ${s(form.fields, 'field')}.`, true);
  else if (p.frames.some((u) => /docs\.google\.com\/forms|typeform\.com|jotform|hsforms|tally\.so/.test(u))) add('contact_form', 'pass', 'The home page has an embedded form.', true);
  else add('contact_form', contactPage ? 'info' : 'fail', `No enquiry form was found on the home page.${elsewhere}`, false);
  const ctas = [...p.links, ...p.buttons].filter((x) => x.visible && x.text.length > 1 && x.text.length < 60 && (CTA_WORDS.test(x.text) || BOOKING_WORDS.test(x.text)));
  const above = ctas.find((x) => x.top >= 0 && x.top < i.fold);
  add('cta_clear', above ? 'pass' : ctas.length ? 'warn' : 'fail', above ? `The first screen has a clear next step ("${above.text}").` : ctas.length ? `A next step ("${ctas[0]!.text}") exists, but not on the first screen.` : 'No button or link asks the visitor to contact, book, order or sign up.', ctas.length);
  // A trade that does not take bookings has not failed anything by lacking them.
  const flow = (id: 'booking' | 'online_store', r: FlowResult, expected: boolean) => add(id, r.state === 'yes' ? 'pass' : r.state === 'unclear' ? 'unknown' : expected ? 'fail' : 'info', r.detail, r.state === 'yes' ? true : r.state === 'no' ? false : null);
  flow('booking', i.booking, i.expects.booking);
  flow('online_store', i.store, i.expects.store);

  /* accessibility */
  const img = p.images;
  if (img.total) add('images_alt', !img.missingAlt ? 'pass' : img.missingAlt / img.total <= 0.2 ? 'warn' : 'fail', img.missingAlt ? `${img.missingAlt} of ${s(img.total, 'image')} have no text description.` : `All ${s(img.total, 'image')} carry a description or are marked as decorative.`, img.missingAlt);
  else add('images_alt', 'info', 'The page has no image elements.', 0);
  if (i.axe) {
    add('contrast', step(i.axe.contrast, 0, 5), i.axe.contrast ? `${s(i.axe.contrast, 'text element')} ${i.axe.contrast === 1 ? 'has' : 'have'} too little contrast against the background (WCAG AA).` : 'No low-contrast text was found (WCAG AA).', i.axe.contrast);
    const serious = i.axe.rules.filter((r) => r.impact === 'critical' || r.impact === 'serious');
    add('a11y', step(serious.length, 0, 2), i.axe.rules.length ? `${s(i.axe.rules.length, 'other accessibility rule')} broken, ${serious.length} of them serious. ${[...serious, ...i.axe.rules.filter((r) => !serious.includes(r))].slice(0, 3).map((r) => r.help).join('; ')}.` : 'No other accessibility problems were found by the automatic test.', i.axe.rules.length);
  }

  const NAMES: Record<string, string> = { en: 'English', ms: 'Malay', zh: 'Chinese', ta: 'Tamil' };
  add('languages', 'info', i.languages.length ? `Languages found on the page: ${i.languages.map((l) => NAMES[l]).join(', ')}.` : 'The page language could not be recognised.', i.languages.join(', ') || null);
  return out;
}
