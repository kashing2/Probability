import type { Page } from 'playwright';
import { priceOf } from '@/lib/analyst';
import { CATALOGUE, itemById } from '@/lib/catalogue';
import { renderDeck, type DeckInput } from '@/lib/concepts/deck';
import type { Mode } from '@/lib/concepts/schema';
import { launchBrowser } from '@/server/browser';
import { proposal } from '@/server/concepts/factory';
import { fontCss } from '@/server/concepts/fonts';
import { currentSite } from '@/server/concepts/service';
import { withOrg } from '@/server/db';
import { saveFile, storage } from '@/server/storage';
import { PermanentError, requireScope, type JobHandler } from '../types';
import { loadOrStop } from './concept-screenshots';
import { DESKTOP, jpeg, openLocal, PHONE } from './concept-shots';

/** The website a concept of this kind amounts to, for a business whose current site gives no reason to recommend one. */
const BY_MODE: Record<Mode, string> = { appointment: 'booking', table: 'booking', stay: 'booking', order: 'ecommerce', quote: 'corporate', visit: 'corporate', enquiry: 'corporate' };
const uri = (b: Buffer) => `data:image/jpeg;base64,${b.toString('base64')}`;

/** Writes the sales presentation (PDF) and a copy of the concept as one HTML file. */
export const conceptExport: JobHandler = async (ctx) => {
  const scope = requireScope(ctx);
  const id = String(ctx.payload.conceptId ?? '');
  await ctx.progress('Reading the record', 0, 4);
  const { c, facts, org, html } = await loadOrStop(scope, id, 'export');
  const { dossier: d, solutions, site, author } = await withOrg(scope, async (sql) => {
    const [u] = scope.userId ? await sql`select name from users where id = ${scope.userId}` : [];
    return { ...(await proposal(sql, scope, c.business_id)), site: await currentSite(sql, c.business_id), author: (u?.name as string) ?? null };
  });
  const siteShot = async (label: string) => {
    const f = site?.files.find((x) => x.label === label);
    return f ? storage.get(f.storage_key).then(uri, () => null) : null;
  };
  const chosen = solutions.length ? solutions.map((s) => s.itemId) : [BY_MODE[c.content.mode]];

  const browser = await launchBrowser();
  let pdf: Buffer, pages: number;
  try {
    await ctx.progress('Taking pictures of the concept', 1, 4);
    // Every page of the presentation carries the label itself, so the pictures inside it leave the label out.
    const hide = (p: Page) => p.addStyleTag({ content: '.label{display:none!important}' });
    const desk = await openLocal(browser, html, { width: 1440, height: 810 });
    await hide(desk);
    const desktop = uri(await desk.screenshot(jpeg));
    // The same proportions as the picture of the current website, so neither side of the comparison is cropped.
    await desk.setViewportSize(DESKTOP);
    const beside = uri(await desk.screenshot(jpeg));
    const full = uri(await desk.screenshot({ ...jpeg, quality: 80, fullPage: true }));
    await desk.context().close();
    const phone = await openLocal(browser, html, PHONE);
    await hide(phone);
    const phones = [uri(await phone.screenshot(jpeg))];
    for (const section of ['services', 'booking'].filter((s) => c.content.order.includes(s as 'services'))) {
      await phone.evaluate((s) => document.getElementById(s)?.scrollIntoView({ block: 'start', behavior: 'instant' }), section);
      phones.push(uri(await phone.screenshot(jpeg)));
    }
    await phone.context().close();

    await ctx.progress('Laying out the presentation', 2, 4);
    const input: DeckInput = {
      content: c.content, direction: c.direction, language: c.language, org, author, facts, date: new Date(), shots: { desktop, beside, full, phones },
      site: site && d.analysis ? { url: site.url, tested: site.finished_at, findings: d.analysis.findings, desktop: await siteShot('desktop'), mobile: await siteShot('mobile') } : null,
      noWebsite: d.business.website_status === 'not_found' ? { searched: d.business.website_checked_at } : null,
      items: chosen.map((x) => { const i = itemById.get(x) ?? CATALOGUE[1]!; return { id: i.id, name: i.name[c.language], ...priceOf(i.id, d.settings), weeks: i.weeks }; })
    };
    const deck = renderDeck({ ...input, fontCss: await fontCss(c.direction, renderDeck(input).replace(/data:image[^"]+/g, '')) });
    const page = await openLocal(browser, deck, { width: 1280, height: 720 });
    pages = await page.locator('section').count();
    pdf = await page.pdf({ width: '1280px', height: '720px', printBackground: true, preferCSSPageSize: true, tagged: true });
  } finally {
    await browser.close();
  }

  await ctx.progress('Saving the files', 3, 4);
  const old = await withOrg(scope, async (sql) => {
    const [still] = await sql`select 1 from concepts where id = ${id} for update`;
    if (!still) throw new PermanentError('The concept was deleted while its presentation was made.');
    const old = await sql`delete from files where concept_id = ${id} and kind = 'export' returning storage_key`;
    const base = { kind: 'export' as const, businessId: c.business_id, conceptId: id };
    await saveFile(sql, scope, { ...base, name: `${c.title}, presentation.pdf`, mime: 'application/pdf', data: pdf, label: 'presentation' });
    await saveFile(sql, scope, { ...base, name: `${c.title}, website concept.html`, mime: 'text/html', data: Buffer.from(html), label: 'html' });
    return old;
  });
  for (const f of old) await storage.delete(f.storage_key).catch(() => {});
  return { pages };
};
