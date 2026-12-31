import type { Browser, Page } from 'playwright';

/** Opens generated HTML with no way to reach a network. Whatever ends up in the page, it cannot load or send anything. */
export async function openLocal(browser: Browser, html: string, o: { width: number; height: number; scale?: number; mobile?: boolean }): Promise<Page> {
  const context = await browser.newContext({ viewport: { width: o.width, height: o.height }, deviceScaleFactor: o.scale ?? 1, isMobile: o.mobile, hasTouch: o.mobile, reducedMotion: 'reduce', offline: true, serviceWorkers: 'block' });
  await context.route('**/*', (r) => r.abort());
  const page = await context.newPage();
  page.setDefaultTimeout(30_000);
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready.then(() => undefined));
  return page;
}
/** The label sticks to the bottom of the window. In a picture of the whole page it belongs after the footer. */
export const releaseLabel = (page: Page) => page.addStyleTag({ content: '.label{position:static!important}' });
export const DESKTOP = { width: 1440, height: 900 };
export const PHONE = { width: 390, height: 844, scale: 2, mobile: true };
export const jpeg = { type: 'jpeg', quality: 88 } as const;
