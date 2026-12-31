import { launchBrowser } from '@/server/browser';
import { loadPage } from '@/server/concepts/service';
import { withOrg } from '@/server/db';
import { AppError } from '@/server/errors';
import { saveFile, storage } from '@/server/storage';
import { PermanentError, requireScope, type JobHandler } from '../types';
import { DESKTOP, jpeg, openLocal, PHONE, releaseLabel } from './concept-shots';

export const loadOrStop = (...a: Parameters<typeof loadPage>) =>
  loadPage(...a).catch((e: unknown) => {
    if (e instanceof AppError && e.status === 404) throw new PermanentError('The concept was deleted before the job started.');
    throw e;
  });

/** Pictures of a concept at two sizes: the first screen and the whole page. They replace the previous set. */
export const conceptScreenshots: JobHandler = async (ctx) => {
  const scope = requireScope(ctx);
  const id = String(ctx.payload.conceptId ?? '');
  const { c, html } = await loadOrStop(scope, id, 'export');
  const shots: { label: string; data: Buffer; width: number; height: number }[] = [];
  const browser = await launchBrowser();
  try {
    for (const [k, [label, view]] of ([['desktop', DESKTOP], ['mobile', PHONE]] as const).entries()) {
      await ctx.progress(`Taking the ${label === 'mobile' ? 'phone' : label} pictures`, k, 2);
      const page = await openLocal(browser, html, view);
      const scale = 'scale' in view ? view.scale : 1;
      shots.push({ label, data: await page.screenshot(jpeg), width: view.width * scale, height: view.height * scale });
      await releaseLabel(page);
      const height = await page.evaluate(() => document.documentElement.scrollHeight);
      shots.push({ label: `${label}-full`, data: await page.screenshot({ ...jpeg, fullPage: true, scale: 'css' }), width: view.width, height });
      await page.context().close();
    }
  } finally {
    await browser.close();
  }
  const old = await withOrg(scope, async (sql) => {
    const [still] = await sql`select 1 from concepts where id = ${id} for update`;
    if (!still) throw new PermanentError('The concept was deleted while its pictures were taken.');
    const old = await sql`delete from files where concept_id = ${id} and kind = 'screenshot' returning storage_key`;
    for (const s of shots) await saveFile(sql, scope, { kind: 'screenshot', name: `${c.title}, ${s.label}.jpg`, mime: 'image/jpeg', data: s.data, label: s.label, width: s.width, height: s.height, businessId: c.business_id, conceptId: id });
    return old;
  });
  for (const f of old) await storage.delete(f.storage_key).catch(() => {});
  return { files: shots.length };
};
