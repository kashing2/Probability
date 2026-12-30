import { CATALOGUE, SERVICE_LABEL } from './catalogue';
import { stateName, date } from './format';
import type { AnalystContent, AnalysisScores, EvidenceItem, Finding, FindingId, WebsiteCheck } from './intel';
import { matchPortfolio, type PortfolioProject } from './portfolio';
import type { OrgSettings } from './settings';
import { industryById, type ServiceId } from './taxonomy';
import type { Business } from './types';

/** Facts about one business, each with an id, a source and a date. Everything the analyst and the drafts say as fact comes from here. */
export interface EvidenceInput {
  business: Business;
  sources: { provider: string; attribution: string | null; retrieved_at: string }[];
  analysis: { url: string; scores: AnalysisScores; findings: Finding[]; finished_at: string | null } | null;
}
const SOURCE_NAME: Record<string, string> = { overture: 'Open business listing', osm: 'OpenStreetMap', google_places: 'Google Places', manual: 'Entered by your team', csv: 'Imported by your team', sample: 'Sample data' };
export const sourceName = (p: string) => SOURCE_NAME[p] ?? p;

export function buildEvidence({ business: b, sources, analysis }: EvidenceInput): EvidenceItem[] {
  const out: EvidenceItem[] = [];
  const src = sources[0];
  const listing = src ? sourceName(src.provider) : 'Your database';
  const at = src?.retrieved_at ?? b.discovered_at;
  const add = (id: string, statement: string, source = listing, when: string | null = at) => out.push({ id, statement, source, at: when });
  const ind = b.industry ? industryById.get(b.industry)?.label.en : null;
  if (ind) add('trade', `Listed as: ${ind}.`);
  const where = [b.address, b.city, stateName(b.state)].filter((x, k, a) => x && a.indexOf(x) === k).join(', ');
  if (where) add('address', `Address: ${where}.`);
  if (b.phone) add('phone', `Publishes the phone number ${b.phone}.`);
  if (b.email) add('email', `Publishes the email address ${b.email}.`);
  if (b.whatsapp_url) add('whatsapp', 'Publishes a WhatsApp link.');
  if (b.socials.length) add('socials', `Has a public page on ${[...new Set(b.socials.map((s) => s.network))].join(', ')}.`);
  if (b.rating !== null && b.review_count) add('reviews', `Rated ${b.rating} from ${b.review_count} reviews.`);
  if (b.opening_hours) add('hours', `Opening hours: ${b.opening_hours}.`);

  const checks = (b.website_checks ?? []) as WebsiteCheck[];
  const last = checks.at(-1);
  if (b.website_status === 'not_found') add('no_website', `No website was found. ${checks.filter((c) => c.result === 'not_found').map((c) => c.detail).slice(-3).join(' ')}`.trim(), 'Website search', b.website_checked_at);
  else if (b.website_url) add('website', `${b.website_status === 'verified' ? 'Website' : 'Listed website'}: ${b.website_url}.`, b.website_status === 'verified' ? 'Website check' : listing, b.website_checked_at ?? at);
  else add('no_website_listed', 'No website is listed. This has not been confirmed by a search.');
  if (b.website_status === 'unavailable' || b.website_status === 'inaccessible') add('website_down', `The website could not be opened${last ? `: ${last.detail}` : '.'}`, 'Website check', b.website_checked_at);
  for (const f of analysis?.findings ?? []) if (f.status === 'fail' || f.status === 'warn' || (f.status === 'pass' && PASS_WORTH_KNOWING.has(f.id))) out.push({ id: `site.${f.id}`, statement: f.detail, source: 'Website check', at: analysis!.finished_at, finding: f.id, ok: f.status === 'pass' });
  return out;
}
const PASS_WORTH_KNOWING = new Set<FindingId>(['booking', 'online_store', 'whatsapp_link', 'contact_form', 'https', 'languages']);

/** Problems in the order a visitor would feel them. */
const PRIORITY: FindingId[] = ['reachable', 'parked', 'mobile_overflow', 'viewport_meta', 'booking', 'online_store', 'cta_clear', 'contact_form', 'load_time', 'whatsapp_link', 'phone_visible', 'https', 'legacy_tech', 'copyright_year', 'text_size', 'tap_targets', 'broken_links', 'page_weight', 'meta_description', 'og_tags', 'structured_data', 'title', 'h1', 'navigation', 'contrast', 'images_alt', 'a11y', 'layout_shift', 'languages', 'font_count', 'email_visible', 'lang'];
const rank = (id?: FindingId) => (id && PRIORITY.includes(id) ? PRIORITY.indexOf(id) : 99);

const GROUPS: { ids: FindingId[]; title: string; why: string }[] = [
  { ids: ['mobile_overflow', 'viewport_meta', 'text_size', 'tap_targets'], title: 'Make the site comfortable on phones', why: 'The phone version was hard to read or use in our test.' },
  { ids: ['cta_clear', 'contact_form', 'phone_visible', 'whatsapp_link'], title: 'Make it easier to enquire', why: 'The home page gives visitors few direct ways to get in touch.' },
  { ids: ['load_time', 'page_weight', 'layout_shift'], title: 'Speed up the first screen', why: 'The page was slow or heavy when we opened it.' },
  { ids: ['legacy_tech', 'copyright_year', 'navigation', 'font_count'], title: 'Refresh the presentation', why: 'The page shows signs of not having been updated for some time.' },
  { ids: ['title', 'meta_description', 'structured_data', 'og_tags', 'h1'], title: 'Help search engines and shared links', why: 'Basic information for search results and link previews is missing.' },
  { ids: ['https', 'broken_links'], title: 'Repair the basics', why: 'Visitors can meet browser warnings or pages that do not open.' }
];

const QUESTIONS: Record<string, string[]> = {
  booking: ['How do customers book today, and who handles it?', 'How often do bookings get missed or changed by phone or chat?'],
  retail: ['Do you already sell or take orders online, and through which channel?', 'Which products bring customers back most often?'],
  other: ['Where do most new enquiries come from today?', 'Which jobs or clients would you like more of?']
};

export const priceOf = (id: string, s: Pick<OrgSettings, 'priceOverrides'>) => {
  const i = CATALOGUE.find((x) => x.id === id)!;
  return { low: s.priceOverrides[id]?.low ?? i.low, high: s.priceOverrides[id]?.high ?? i.high };
};
/** Catalogue items for the recommended services. A business that needs a website and bookings needs one booking website, not two sites. */
export function pickItems(services: string[], small: boolean) {
  const ids: string[] = [];
  const has = (s: ServiceId) => services.includes(s);
  if (has('booking')) ids.push('booking');
  else if (has('ecommerce')) ids.push('ecommerce');
  else if (has('website')) ids.push(small ? 'landing' : 'corporate');
  if (has('ecommerce') && !ids.includes('ecommerce')) ids.push('ecommerce');
  if (has('design') && !ids.length) ids.push('uiux');
  if (has('system')) ids.push('crm');
  if (has('ai')) ids.push('automation');
  if (has('app')) ids.push('app-commerce');
  if (has('dashboard')) ids.push('ops');
  if (has('custom')) ids.push('webapp');
  return ids.slice(0, 3);
}
const REASON: Record<string, (b: Business) => string> = {
  booking: () => 'The trade usually works by appointment or reservation, and no online booking was seen.',
  ecommerce: () => 'The trade sells goods, and no online ordering was seen.',
  corporate: (b) => (b.website_url ? 'The current website has several problems that are quicker to solve with a rebuild.' : 'There is no website of its own to send customers to.'),
  landing: (b) => (b.website_url ? 'A single clear page would replace the current one.' : 'A single clear page would give customers somewhere to check services, hours and contacts.'),
  uiux: () => 'The site works but its layout and next steps are unclear.',
  crm: () => 'Worth raising if enquiries or bookings are tracked by hand. To be confirmed in conversation.',
  automation: () => 'Worth raising if the same replies are typed every day. To be confirmed in conversation.',
  'app-commerce': () => 'Only worth raising if repeat customers are a large share of business.',
  ops: () => 'Only worth raising if stock or jobs are tracked by hand.',
  webapp: () => 'Only worth raising if off-the-shelf tools do not fit.'
};

export function rulesReport(i: { business: Business; evidence: EvidenceItem[]; scores: AnalysisScores | null; settings: Pick<OrgSettings, 'priceOverrides'>; portfolio: PortfolioProject[] }): AnalystContent {
  const { business: b, evidence } = i;
  const has = (id: string) => evidence.some((e) => e.id === id);
  const problems = evidence.filter((e) => e.finding && !e.ok).sort((x, y) => rank(x.finding) - rank(y.finding));
  const ind = b.industry ? industryById.get(b.industry) : undefined;
  const city = b.city ?? b.district ?? stateName(b.state);
  const trade = ind ? ind.label.en.toLowerCase() : 'an unclassified trade';
  const site = b.website_status === 'verified' || (!!b.website_url && b.website_status !== 'not_found');

  const presence = b.website_status === 'not_found'
    ? `A search found no website for this business.${b.socials.length ? ` It has a public page on ${b.socials.map((s) => s.network).join(', ')}, which is its main visible presence.` : ''}`
    : site
      ? i.scores
        ? `The website opens and scored ${i.scores.overall ?? 'n/a'} of 100 in our check (mobile ${i.scores.mobile ?? 'n/a'}, design ${i.scores.design ?? 'n/a'}, enquiry flow ${i.scores.conversion ?? 'n/a'}).`
        : has('website_down') ? 'A website is known, but it could not be opened when we checked.' : 'A website is listed but has not been analysed yet.'
      : `Our sources list no website, and this has not been confirmed.${b.socials.length ? ' There is a public social page.' : ''}`;
  const headline = !site
    ? 'The main opening is a first website that customers can find, check and act on.'
    : problems.length ? `The clearest openings are ${problems.slice(0, 3).map((p) => LABEL[p.finding!] ?? p.finding).join(', ')}.` : i.scores ? 'The website is in good order, so an offer should focus on systems rather than a redesign.' : 'Analyse the website before making an offer.';

  const observed: AnalystContent['observed'] = [];
  const presenceId = ['no_website', 'website_down', 'no_website_listed'].find(has);
  if (presenceId) observed.push({ text: evidence.find((e) => e.id === presenceId)!.statement, evidence: [presenceId] });
  for (const p of problems.slice(0, 7)) observed.push({ text: p.statement, evidence: [p.id] });

  const opportunities: AnalystContent['opportunities'] = [];
  if (!site) opportunities.push({ title: 'A website of its own', why: 'Customers who search by name would find a page the business controls, with services, location and a direct way to enquire.', evidence: [presenceId ?? 'no_website_listed', ...(has('socials') ? ['socials'] : [])] });
  if (ind?.booking && !passed(evidence, 'booking')) opportunities.push({ title: 'Online booking', why: `${ind.label.en} usually work by appointment or reservation. Online booking lets customers ask for a time outside opening hours.`, evidence: ['site.booking', 'trade'].filter(has) });
  if (ind?.retail && !passed(evidence, 'online_store')) opportunities.push({ title: 'Online ordering', why: 'The trade sells goods that can be ordered online for delivery or pickup.', evidence: ['site.online_store', 'trade'].filter(has) });
  for (const g of GROUPS) {
    const hit = g.ids.map((id) => `site.${id}`).filter((id) => problems.some((p) => p.id === id));
    if (hit.length) opportunities.push({ title: g.title, why: g.why, evidence: hit });
  }

  const small = !site && b.recommended_services.length <= 1;
  const solutions = pickItems(b.recommended_services, small).map((id) => {
    const c = CATALOGUE.find((x) => x.id === id)!;
    return { service: c.service, itemId: id, name: c.name.en, reason: REASON[id]?.(b) ?? '', ...priceOf(id, i.settings), weeks: c.weeks };
  });
  const main = solutions[0];
  const complexity: AnalystContent['complexity'] = !main ? 'low' : main.weeks[1] >= 8 ? 'high' : main.weeks[1] >= 4 ? 'medium' : 'low';
  const assumptions = [
    ind?.booking ? `${ind.label.en} customers probably prefer to book a time online. We have not asked this business.` : ind?.retail ? 'Regular customers would probably order online if they could. We have not asked this business.' : 'The business probably wants more enquiries. We have not asked.',
    ...(b.website_status === 'unknown' && !b.website_url ? ['It probably has no website, because the source lists none. The source can be wrong.'] : []),
    'Budget, decision maker and timing are unknown.'
  ];
  return {
    summary: `${b.name} is listed under ${trade}${city ? ` in ${city}` : ''}. ${headline}`,
    presence, observed, assumptions, opportunities: opportunities.slice(0, 5), solutions,
    scope: main ? SCOPE[main.itemId] ?? `${main.name}, planned in a short discovery call.` : 'Nothing to propose until the website has been analysed.',
    complexity,
    complexityReason: main ? `${main.name} usually takes ${main.weeks[0]} to ${main.weeks[1]} weeks.` : 'No work is proposed yet.',
    approach: approach(b),
    questions: [...(ind?.booking ? QUESTIONS.booking! : ind?.retail ? QUESTIONS.retail! : QUESTIONS.other!), site ? 'Who looks after the website today, and what would you change first?' : 'Have you had a website before? What happened to it?', 'Which languages do your customers use with you?', 'Who else would be part of this decision?'],
    portfolio: matchPortfolio(i.portfolio, b.industry, b.recommended_services).slice(0, 3).map((m) => ({ id: m.project.id, name: m.project.name, url: m.project.url, reason: `${m.reason}${m.needs_permission ? ' Confirm the client’s permission before showing it.' : ''}` }))
  };
}
const passed = (e: EvidenceItem[], id: FindingId) => e.some((x) => x.finding === id && x.ok);
const LABEL: Partial<Record<FindingId, string>> = {
  mobile_overflow: 'the phone layout', viewport_meta: 'the phone layout', booking: 'online booking', online_store: 'online ordering', cta_clear: 'a clear next step', contact_form: 'an enquiry form', load_time: 'loading time', whatsapp_link: 'a WhatsApp link',
  phone_visible: 'a visible phone number', https: 'a secure connection', legacy_tech: 'old page technology', copyright_year: 'an old copyright year', text_size: 'small text on phones', tap_targets: 'small buttons on phones', broken_links: 'broken links', page_weight: 'page size',
  meta_description: 'search descriptions', og_tags: 'link previews', structured_data: 'search data', title: 'the page title', h1: 'the main heading', navigation: 'navigation', contrast: 'text contrast', images_alt: 'image descriptions', a11y: 'accessibility'
};
const SCOPE: Record<string, string> = {
  landing: 'One page with services, photos supplied by the business, opening hours, map, WhatsApp button and enquiry form, in up to three languages.',
  corporate: 'Home, services, about and contact pages, WhatsApp button, enquiry form, search basics and training to edit the content.',
  booking: 'Service pages, a booking form with times and staff, confirmation messages, and a simple calendar for the team.',
  ecommerce: 'Product catalogue, cart, online payment with a local gateway, order notifications and a simple stock list.',
  uiux: 'Redesign of the main pages with clearer hierarchy and next steps, handed over as a design file or applied to the current site.'
};
function approach(b: Business) {
  if (b.do_not_contact) return 'Do not contact this business.';
  const via = b.whatsapp_url ? 'WhatsApp, using the link it publishes' : b.phone ? 'a short phone call to the published number' : b.email ? 'email to the published address' : b.socials.length ? 'a message to its public page' : 'a visit, because no contact channel is published';
  return `Start with ${via}. Mention one observed fact, offer to show an idea, and ask one question. Do not quote a price before hearing how they work.`;
}

/* ---------- guards for model output ---------- */

/** Claims we never make: money or customers lost, guaranteed results, false familiarity. */
const FORBIDDEN = [
  /\b(los(e|es|ing|t)|miss(es|ing|ed)?( out)?( on)?|cost(s|ing)?( you)?|leav(e|es|ing))\b[^.]{0,40}(\bRM|\$|%|\brevenue|\bsales|\bcustomers?\b.{0,12}\b(every|per|a) (day|week|month|year))/i,
  /\b(guarantee[ds]?|definitely will|100%)\b/i, /\b(kehilangan|kerugian|rugi)\b[^.]{0,40}(RM|%|jualan|pelanggan)/i, /(损失|流失|失去)[^。]{0,16}(RM|％|%|客户|顾客|营业额|收入|生意)/,
  /\b(as (we )?discussed|following up on our (call|chat|meeting)|good to (talk|speak|meet) (to|with) you (again|earlier))\b/i
];
export const unsafeClaim = (t: string) => FORBIDDEN.some((r) => r.test(t));
/** Numbers in the text that no evidence contains. Used to reject figures a model made up. */
export function inventedNumbers(text: string, evidence: string[]): string[] {
  const digits = (s: string) => s.replace(/(?<=\d)[,\s](?=\d{3}\b)/g, '').match(/\d+(\.\d+)?/g) ?? [];
  const known = new Set(evidence.flatMap(digits));
  return digits(text).filter((n) => !known.has(n) && Number(n) > 3);
}
/** Drops anything a model wrote that cites nothing real, invents figures or makes a claim we do not make. */
export function guardReport(c: Pick<AnalystContent, 'summary' | 'presence' | 'observed' | 'assumptions' | 'opportunities' | 'approach' | 'questions'>, evidence: EvidenceItem[], fallback: AnalystContent): AnalystContent {
  const ids = new Set(evidence.map((e) => e.id));
  const facts = evidence.map((e) => e.statement);
  const ok = (t: string) => !unsafeClaim(t) && !inventedNumbers(t, facts).length;
  const cited = <T extends { evidence: string[] }>(x: T) => ({ ...x, evidence: x.evidence.filter((e) => ids.has(e)) });
  const observed = c.observed.map(cited).filter((o) => o.evidence.length && ok(o.text));
  const opportunities = c.opportunities.map(cited).filter((o) => o.evidence.length && ok(`${o.title} ${o.why}`));
  return {
    ...fallback,
    summary: ok(c.summary) ? c.summary : fallback.summary, presence: ok(c.presence) ? c.presence : fallback.presence,
    observed: observed.length ? observed : fallback.observed, opportunities: opportunities.length ? opportunities : fallback.opportunities,
    assumptions: c.assumptions.filter((a) => !unsafeClaim(a)).slice(0, 6), approach: unsafeClaim(c.approach) ? fallback.approach : c.approach, questions: c.questions.filter((q) => !unsafeClaim(q)).slice(0, 8)
  };
}
export const serviceName = (s: string) => SERVICE_LABEL[s as ServiceId]?.en ?? s;
export const evidenceDate = (e: EvidenceItem) => (e.at ? date(e.at) : 'Undated');
