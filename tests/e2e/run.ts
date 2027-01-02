/**
 * The first milestone in a real browser against the production build: create an account, import and discover leads,
 * filter, open one, test its website, read the score and the analysis, approve a draft, make a private concept,
 * move the lead, plan a follow-up, and find it all again after signing out and in.
 *   npm run build && npm run test:e2e        E2E_DATABASE_URL (name must end in "test"), E2E_PORT
 */
import { spawn } from 'node:child_process';
import { mkdirSync, rmSync } from 'node:fs';
import postgres from 'postgres';
import { chromium, type Page } from 'playwright';
import { migrate } from '../../scripts/migrate';
import { startSites } from '../fixtures/sites';

const DB = process.env.E2E_DATABASE_URL ?? (/test$/.test(process.env.DATABASE_URL ?? '') ? process.env.DATABASE_URL! : 'postgres://scout:scout@localhost:5432/scout_e2e_test');
const PORT = Number(process.env.E2E_PORT) || 3190;
const BASE = `http://localhost:${PORT}`;
const OUT = 'var/e2e';
if (!/test$/.test(new URL(DB).pathname)) throw new Error('Refusing to reset a database whose name does not end in "test".');
Object.assign(process.env, { DATABASE_URL: DB, APP_URL: BASE, STORAGE_DIR: './var/e2e-storage', ALLOW_SIGNUP: 'false', AI_PROVIDER: '', AI_API_KEY: '' });

const admin = postgres(DB.replace(/\/[^/]+$/, '/postgres'), { max: 1, onnotice: () => {} });
const name = new URL(DB).pathname.slice(1);
if (!(await admin`select 1 from pg_database where datname = ${name}`).length) await admin.unsafe(`create database "${name.replace(/"/g, '')}"`);
await admin.end();
const sql = postgres(DB, { max: 2, onnotice: () => {} });
await sql`drop schema public cascade`;
await sql`create schema public`;
await migrate(DB, () => {});
rmSync(OUT, { recursive: true, force: true });
mkdirSync(OUT, { recursive: true });

// One town and four listings stand in for the open dataset.
await sql`insert into geo_divisions (id, country, subtype, name, aliases, state, population, center, geom) values ('ipoh', 'MY', 'locality', 'Ipoh', '{ipoh}', 'MY-08', 750000, st_setsrid(st_point(101.09, 4.6), 4326), st_multi(st_makeenvelope(100.9, 4.4, 101.3, 4.8, 4326)))`;
await sql`insert into dataset_syncs (dataset, country, release, status, rows, finished_at) values ('overture', 'MY', 'e2e', 'succeeded', 4, now())`;
for (const [k, n, phone] of [[1, 'Klinik Gigi Permai', '+6055450001'], [2, 'Klinik Gigi Damai', '+6055450002'], [3, 'Klinik Gigi Indah', '+6055450003'], [4, 'Klinik Gigi Aman', '+6055450004']] as const)
  await sql`insert into open_places (id, country, name, name_norm, category, phones, confidence, presence, release, locality, state, geom, source_updated_at)
    values (${`e${k}`}, 'MY', ${n}, ${n.toLowerCase()}, 'dentist', ${[phone]}, 0.95, 'none', 'e2e', 'Ipoh', 'MY-08', st_setsrid(st_point(${101.08 + k / 100}, 4.6), 4326), now())`;

const sites = await startSites();
// The same server the container runs. Values set here win over those in .env.
const web = spawn('node', ['scripts/start.mjs'], { env: { ...process.env, PORT: String(PORT), HOSTNAME: '127.0.0.1' }, stdio: ['ignore', 'ignore', 'inherit'] });
// The worker runs here, because only a test may let the website check reach a local fixture site.
const { claim, run } = await import('../../src/worker/runner');
const { handlers } = await import('../../src/worker/handlers');
const analyze = await import('../../src/worker/handlers/analyze-site');
let working = true;
const worker = (async () => {
  while (working) {
    const j = await claim(Object.keys(handlers));
    if (!j) await new Promise((r) => setTimeout(r, 200));
    else await run(j, j.kind === 'analyze_site' ? (c) => analyze.run(c, { egress: { fixtures: sites.fixtures, upstream: null } }) : await handlers[j.kind as keyof typeof handlers]!());
  }
})();

const browser = await chromium.launch();
const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 }, acceptDownloads: true });
const page = await ctx.newPage();
page.setDefaultTimeout(10_000);
const errors: string[] = [];
const watch = (p: Page) => { p.on('pageerror', (e) => errors.push(e.message)); p.on('console', (m) => m.type() === 'error' && !/status of 4\d\d/.test(m.text()) && errors.push(m.text())); };
watch(page);
const button = (n: string | RegExp, p = page) => p.getByRole('button', { name: n });
const tab = (n: string) => page.getByRole('tab', { name: n }).click();
let step = 0;
async function test(title: string, fn: () => Promise<unknown>) {
  const t = Date.now();
  step++;
  try {
    await fn();
    console.log(`  ok  ${step}. ${title} (${Date.now() - t} ms)`);
  } catch (e) {
    await page.screenshot({ path: `${OUT}/failed.png`, fullPage: true }).catch(() => {});
    console.error(`  FAILED  ${step}. ${title}\n${e instanceof Error ? e.message : e}\nAt ${page.url()}, picture in ${OUT}/failed.png`);
    throw e;
  }
}
const eq = (a: unknown, b: unknown, what: string) => { if (a !== b) throw new Error(`${what}: expected ${b}, got ${a}`); };

let failed = false;
let lead = '';
let share = '';
try {
  for (let k = 0; k < 60 && !(await fetch(`${BASE}/login`).then((r) => r.ok, () => false)); k++) await new Promise((r) => setTimeout(r, 500));

  await test('creates an account', async () => {
    await page.goto(BASE);
    await page.waitForURL(/login|signup/);
    await page.goto(`${BASE}/signup`);
    await page.getByLabel('Your name').fill('Kai');
    await page.getByLabel('Company name').fill('Studio Ujian');
    await page.getByLabel(/email/i).fill('kai@example.test');
    await page.getByLabel(/password/i).fill('a-long-password');
    await page.locator('button[type=submit]').click();
    await page.getByRole('heading', { name: /Good (morning|afternoon|evening), Kai/ }).waitFor();
  });
  await test('imports a CSV file and reports what was wrong with it', async () => {
    await page.goto(`${BASE}/leads`);
    await button(/add leads/i).first().click();
    await button(/import a spreadsheet/i).click();
    const csv = 'Business Name,Website,Phone,City,Industry\nKlinik Pergigian Sinar,http://good.test/,05-255 1234,Ipoh,dental\nAircond Lama,http://old.test/,05-254 1111,Ipoh,homeservices\n,,,,\n';
    await page.locator('input[type=file]').setInputFiles({ name: 'leads.csv', mimeType: 'text/csv', buffer: Buffer.from(csv) });
    await button('Check rows').click();
    await button(/^import 2 rows/i).click();
    await page.getByText('Import finished').waitFor();
    eq((await sql`select count(*)::int as n from businesses`)[0]!.n, 2, 'imported leads');
  });
  await test('finds businesses from a sentence and saves one', async () => {
    await page.goto(`${BASE}/discover?q=${encodeURIComponent('klinik gigi di Ipoh tanpa laman web')}`);
    await page.getByText('Klinik Gigi Permai').first().waitFor();
    await page.getByRole('checkbox', { name: /Klinik Gigi Permai/ }).check();
    await button('Save 1').click();
    await button('View leads').waitFor();
    eq((await sql`select website_status from businesses where name = 'Klinik Gigi Permai'`)[0]?.website_status, 'unknown', 'a listing without a website stays unconfirmed');
  });
  await test('searches and filters the database', async () => {
    await page.goto(`${BASE}/leads`);
    await page.getByText('3 leads').first().waitFor();
    await page.getByPlaceholder(/search name/i).fill('aircond');
    await page.getByText('Klinik Gigi Permai').waitFor({ state: 'detached' });
    await page.getByRole('link', { name: /Aircond Lama/ }).first().click();
    await page.waitForURL(/leads\/[0-9a-f-]{36}/);
    lead = page.url().split('/').pop()!.split('?')[0]!;
  });
  await test('tests the website and shows screenshots and findings', async () => {
    await button('Check website').click();
    await tab('Website');
    await page.locator('img[src*="/api/files/"]').first().waitFor({ timeout: 60_000 });
    eq((await sql`select count(*)::int as n from files where kind = 'screenshot'`)[0]!.n >= 3, true, 'desktop, tablet and phone screenshots');
    await page.screenshot({ path: `${OUT}/website.png` });
  });
  await test('explains the score and writes an analysis from evidence', async () => {
    await page.goto(`${BASE}/leads/${lead}`);
    await page.getByText(/Poor mobile experience/).waitFor();
    await button('Write the report').click();
    await page.getByText(/rules engine/i).first().waitFor();
    const [r] = await sql`select content, evidence from analyst_reports where business_id = ${lead}`;
    const ids = new Set(r!.evidence.map((e: { id: string }) => e.id));
    eq(r!.content.observed.every((o: { evidence: string[] }) => o.evidence.length && o.evidence.every((x) => ids.has(x))), true, 'every observation cites evidence');
    await page.screenshot({ path: `${OUT}/analysis.png` });
  });
  await test('drafts a message that only a person can approve', async () => {
    await tab('Messages');
    await page.getByLabel('Language', { exact: true }).selectOption('ms');
    await button('Write a draft').click();
    await button('Approve').click();
    await page.getByRole('dialog').getByRole('button', { name: /approve/i }).click();
    await page.getByRole('article', { name: /approved/i }).waitFor();
    eq((await sql`select status from message_drafts`)[0]!.status, 'approved', 'draft status');
    eq((await sql`select count(*)::int as n from activities where direction = 'out'`)[0]!.n, 0, 'contacts made');
  });
  await test('makes a private website concept', async () => {
    await tab('Concepts');
    await button('Generate website concept').click();
    await page.getByRole('dialog').getByRole('button', { name: 'Generate website concept' }).click();
    await page.waitForURL(/studio\/[0-9a-f-]{36}/);
    await page.locator('iframe').first().waitFor();
    eq(/Aircond Lama/.test(await page.frameLocator('iframe').first().locator('body').innerText()), true, 'the concept names the business');
    await page.screenshot({ path: `${OUT}/studio.png` });
    await button('Share').click();
    await button('Create link').click();
    share = await page.getByLabel('Private link').inputValue();
  });
  await test('opens the concept for someone with the link only, labelled as unofficial', async () => {
    const guest = await browser.newContext();
    const p = await guest.newPage();
    watch(p);
    const res = await p.goto(share);
    eq(res?.status(), 200, 'private link');
    eq(/noindex/.test(res!.headers()['x-robots-tag'] ?? ''), true, 'hidden from search engines');
    eq(/unofficial|not (the|an) official|concept/i.test(await p.locator('body').innerText()), true, 'unofficial label');
    eq((await p.goto(`${share.slice(0, -4)}aaaa`))?.status(), 404, 'wrong link');
    eq((await p.request.get(`${BASE}/api/businesses/${lead}`)).status(), 401, 'guest reading a lead');
    await guest.close();
  });
  await test('moves the lead and schedules a follow-up', async () => {
    await page.goto(`${BASE}/leads/${lead}`);
    await page.getByLabel(/stage of/i).first().selectOption('qualified');
    await page.waitForFunction(() => true);
    await page.locator('section', { hasText: 'Follow-ups' }).getByRole('button', { name: 'Schedule' }).click();
    await page.getByLabel('What needs to be done').fill('Call about the phone version');
    await page.getByRole('dialog').getByRole('button', { name: /schedule|save|add/i }).last().click();
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    await page.goto(`${BASE}/pipeline`);
    await page.getByText('Aircond Lama').first().waitFor();
  });
  await test('still has everything after signing out and in', async () => {
    await page.request.post(`${BASE}/api/auth/logout`, { headers: { origin: BASE } });
    await page.goto(`${BASE}/leads/${lead}`);
    await page.waitForURL(/login/);
    await page.getByLabel(/email/i).fill('kai@example.test');
    await page.getByLabel(/password/i).fill('a-long-password');
    await page.locator('button[type=submit]').click();
    await page.waitForURL((u) => !u.pathname.startsWith('/login'));
    await page.goto(`${BASE}/follow-ups`);
    await page.getByText('Call about the phone version').first().waitFor();
    const [b] = await sql`select stage, opportunity_score, website_status, (select count(*)::int from concepts) as concepts from businesses where id = ${lead}`;
    eq(b!.stage, 'qualified', 'stage');
    eq(b!.website_status, 'verified', 'website status');
    eq(b!.concepts, 1, 'concepts');
    await page.goto(BASE);
    await page.screenshot({ path: `${OUT}/overview.png` });
  });
  await test('lets an invited viewer look, but not change, share or export', async () => {
    await page.goto(`${BASE}/settings?tab=team`);
    await page.getByLabel('Email', { exact: true }).fill('mei@example.test');
    await page.getByLabel('Role', { exact: true }).selectOption('viewer');
    await button('Create link').click();
    const url = await page.getByLabel('Invitation link').inputValue();
    const other = await browser.newContext({ viewport: { width: 1440, height: 900 } });
    const p = await other.newPage();
    p.setDefaultTimeout(10_000);
    watch(p);
    await p.goto(url);
    await p.getByLabel('Your name').fill('Mei');
    await p.getByLabel('Password').fill('another-long-password');
    await p.locator('button[type=submit]').click();
    await p.waitForURL((u) => !u.pathname.startsWith('/invite'));
    await p.goto(`${BASE}/leads/${lead}`);
    await p.getByRole('heading', { name: 'Aircond Lama' }).waitFor();
    for (const n of ['Check website', 'Draft a message', 'Edit', 'More actions']) eq(await button(n, p).count(), 0, `"${n}" for a viewer`);
    const call = async (method: string, path: string, data?: unknown) => (await p.request.fetch(`${BASE}/api/${path}`, { method, data, headers: { origin: BASE } })).status();
    eq(await call('GET', `businesses/${lead}`), 200, 'viewer reads a lead');
    eq(await call('PATCH', `businesses/${lead}`, { name: 'Changed' }), 403, 'viewer edits a lead');
    eq(await call('GET', 'businesses/export'), 403, 'viewer exports leads');
    eq(await call('GET', 'workspace/export'), 403, 'viewer exports the workspace');
    eq(await call('POST', 'invites', { email: 'x@example.test', role: 'admin' }), 403, 'viewer invites someone');
    await other.close();
  });
  await test('switches the interface to Chinese and back, and leaves the business name alone', async () => {
    await page.goto(`${BASE}/leads/${lead}`);
    const title = await page.locator('main h1').innerText();
    await page.getByRole('button', { name: '中文' }).first().click();
    await page.getByRole('link', { name: '客户资料库' }).first().waitFor();
    eq(await page.locator('html').getAttribute('lang'), 'zh-Hans', 'page language');
    await page.reload(); // The choice has to survive a fresh page from the server.
    await page.getByRole('link', { name: '客户资料库' }).first().waitFor();
    eq(await page.locator('main h1').innerText(), title, 'business name');
    await page.getByRole('button', { name: 'English' }).first().click();
    await page.getByRole('link', { name: 'Lead Database' }).first().waitFor();
    eq(await page.locator('html').getAttribute('lang'), 'en', 'page language');
  });
  await test('draws leads on the map and counts an area', async () => {
    // A lead saved from the open listings has a position. The map only lists leads that do.
    const [n] = await sql`select count(*)::int as n from businesses where geom is not null and merged_into is null`;
    eq(n!.n > 0, true, 'a lead with a position');
    await page.goto(`${BASE}/map`);
    const list = page.getByRole('region', { name: 'Leads in view' }).or(page.getByLabel('Leads in view')).first();
    await list.getByText('Klinik Gigi').first().waitFor();
    // Hiding the leads has to change the picture, or nothing was drawn in the first place.
    const canvas = page.locator('canvas.maplibregl-canvas');
    const settle = async () => { let last: Buffer = Buffer.alloc(0); for (;;) { const now = await canvas.screenshot(); if (now.equals(last)) return now; last = now; await page.waitForTimeout(400); } };
    const shown = await settle();
    await page.getByRole('switch', { name: /My leads/ }).click();
    await page.waitForTimeout(400);
    eq((await settle()).equals(shown), false, 'map without leads looks the same');
    await page.getByRole('switch', { name: /My leads/ }).click();
    await tab('Area');
    await button('Use current view').click();
    await page.getByRole('group', { name: 'Show' }).or(page.getByRole('radiogroup', { name: 'Show' })).getByText('My leads').click();
    await page.getByLabel('Leads in this area').getByText('Klinik Gigi').first().waitFor();
    await page.screenshot({ path: `${OUT}/map.png` });
  });
  await test('shows analytics that match the database, and downloads them', async () => {
    await page.goto(`${BASE}/analytics?period=all`);
    const [n] = await sql`select count(*)::int as n from businesses where merged_into is null and not is_sample`;
    await page.locator(`li[aria-label^="Discovered: ${n!.n},"]`).first().waitFor({ state: 'attached' });
    await button('Download CSV').click();
    const [file] = await Promise.all([page.waitForEvent('download'), page.getByRole('menuitem').first().click()]);
    eq(/\.csv$/.test(file.suggestedFilename()), true, 'file name');
    await page.screenshot({ path: `${OUT}/analytics.png` });
  });
  await test('tags several leads at once on a phone', async () => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(`${BASE}/leads`);
    await button('Select').click();
    const boxes = page.getByRole('checkbox', { name: /^Select / });
    await boxes.nth(0).check();
    await boxes.nth(1).check();
    await page.getByText('2 selected').waitFor();
    await page.screenshot({ path: `${OUT}/phone-bulk.png` });
    await button('Tags').click();
    await page.getByRole('menuitem', { name: 'Add tags' }).click();
    await page.getByRole('dialog').getByRole('textbox').fill('route-a');
    await page.keyboard.press('Enter');
    await page.getByRole('dialog').getByRole('button', { name: 'Add tags' }).click();
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    eq((await sql`select count(*)::int as n from businesses where 'route-a' = any(tags)`)[0]!.n, 2, 'tagged leads');
  });
  await test('opens every section on a phone without errors or sideways scrolling', async () => {
    await page.setViewportSize({ width: 390, height: 844 });
    for (const path of ['/', '/discover', '/map', '/leads', `/leads/${lead}`, '/analysis', '/opportunities', '/studio', '/pipeline', '/follow-ups', '/portfolio', '/analytics', '/automation', '/settings']) {
      const res = await page.goto(`${BASE}${path}`);
      eq(res?.status(), 200, path);
      await page.locator('main h1, main [role=application], main canvas, main input').first().waitFor();
      eq(await page.evaluate(() => document.documentElement.scrollWidth > innerWidth), false, `${path} scrolls sideways`);
    }
  });
  await test('raised no browser errors', async () => eq(errors.join('\n'), '', 'errors'));
  console.log(`\n${step} steps passed. Screenshots in ${OUT}.`);
} catch {
  failed = true;
} finally {
  working = false;
  await browser.close();
  web.kill();
  await worker.catch(() => {});
  await sites.close();
  await sql.end();
}
process.exit(failed ? 1 : 0);
