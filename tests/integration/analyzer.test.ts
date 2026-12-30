import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { FINDING_IDS, type FindingId } from '@/lib/intel';
import { analyzeSite } from '@/server/analyzer';
import { queueAnalysis } from '@/server/analyzer/queue';
import type { SiteReport } from '@/server/analyzer/types';
import { createBusiness, getBusiness, updateBusiness } from '@/server/businesses';
import { closeDb, system, withOrg } from '@/server/db';
import { storage } from '@/server/storage';
import { run } from '@/worker/handlers/analyze-site';
import type { JobContext } from '@/worker/types';
import { startSites } from '../fixtures/sites';
import { makeOrg } from './helpers';

let sites: Awaited<ReturnType<typeof startSites>>;
beforeAll(async () => void (sites = await startSites()));
afterAll(async () => {
  await sites.close();
  await closeDb();
});
const analyze = (host: string, o = {}) => analyzeSite(`http://${host}/`, { egress: { fixtures: sites.fixtures, upstream: null }, expects: { booking: true, store: false }, ...o });
const of = (r: SiteReport) => Object.fromEntries(r.findings.map((f) => [f.id, f.status])) as Record<FindingId, string>;

describe('the analyser against real pages in a real browser', { timeout: 90_000 }, () => {
  it('gives a good modern site good marks and full evidence', async () => {
    const r = await analyze('good.test');
    expect(r.status).toBe('verified');
    expect(r.findings.map((f) => f.id)).toEqual([...FINDING_IDS]);
    const s = of(r);
    for (const id of ['viewport_meta', 'mobile_overflow', 'tap_targets', 'text_size', 'load_time', 'title', 'meta_description', 'h1', 'structured_data', 'phone_visible', 'whatsapp_link', 'contact_form', 'booking', 'cta_clear', 'copyright_year', 'legacy_tech', 'contrast', 'broken_links'] as const) expect(`${id} ${s[id]}`).toBe(`${id} pass`);
    expect(s.https).toBe('fail'); // the fixture has no certificate
    expect(r.scores.overall).toBeGreaterThan(85);
    expect(r.detected).toMatchObject({ phones: ['+60 5 255 1234'], emails: ['hello@sinar.example.my'], whatsapp: ['https://wa.me/60123456789'], languages: ['en', 'ms'] });
    expect(r.metrics.bytes).toBeGreaterThan(1000);
    expect(r.shots.map((x) => x.label).sort()).toEqual(['desktop', 'desktop-full', 'mobile', 'mobile-full', 'tablet']);
    for (const x of r.shots) expect(x.data.subarray(0, 3).toString('hex')).toBe('ffd8ff');
    // Ordinary visits only: three page loads, and we say who we are.
    expect([...sites.agents].filter((a) => a.includes('Mozilla')).every((a) => a.endsWith('KodeScout/1.0'))).toBe(true);
    expect(sites.hits.filter((h) => h === 'good.test /enquire')).toEqual([]);
  });

  it('measures what is wrong with an outdated site', async () => {
    const r = await analyze('old.test');
    const s = of(r);
    expect(r.status).toBe('verified');
    for (const id of ['viewport_meta', 'mobile_overflow', 'text_size', 'meta_description', 'copyright_year', 'legacy_tech', 'images_alt', 'broken_links', 'booking'] as const) expect(`${id} ${s[id]}`).toBe(`${id} fail`);
    expect(r.findings.find((f) => f.id === 'copyright_year')!.value).toBe(2011);
    expect(r.scores.mobile).toBeLessThanOrEqual(30);
    expect(r.scores.design).toBeLessThan(40);
    expect(r.scores.overall).toBeLessThan(50);
    expect(r.detected.technologies).toContain('jQuery 1.4.2');
  });

  it('stops at a robot check, a parked page, a server error and robots.txt, and says which', async () => {
    const [c, p, b, n] = [await analyze('challenge.test'), await analyze('parked.test'), await analyze('broken.test'), await analyze('norobots.test')];
    expect([c.status, p.status, b.status, n.status]).toEqual(['inaccessible', 'unavailable', 'unavailable', 'inaccessible']);
    expect(c.explanation).toContain('robot check');
    expect(p.explanation).toContain('for sale');
    expect(b.explanation).toContain('503');
    expect(n.explanation).toContain('robots.txt');
    expect(sites.hits.filter((h) => h === 'norobots.test /')).toHaveLength(1); // the address lookup, never the browser
    for (const r of [c, p, b, n]) expect([r.scores.overall, r.maturity, of(r).viewport_meta]).toEqual([null, null, 'unknown']);
  });

  it('keeps a hostile page away from our own network', async () => {
    const r = await analyze('hostile.test');
    expect(r.status).toBe('verified');
    expect(sites.hits.filter((h) => h.includes('secret') || h.includes('latest') || h.includes('sw.js'))).toEqual([]);
    expect(r.blockedHosts.some((h) => h.startsWith('127.0.0.1'))).toBe(true);
    expect(r.blockedHosts.some((h) => h.startsWith('169.254.169.254'))).toBe(true);
    expect(JSON.stringify(r)).not.toMatch(/SECRET|LEAK/);
    const red = await analyze('redirect.test');
    expect([red.status, red.shots.length]).toEqual(['inaccessible', 0]);
  });

  it('reports a block by our own network as unknown, never as a fault of the website', async () => {
    const http = await import('node:http');
    const proxy = http.createServer();
    proxy.on('connect', (_q, c) => c.end('HTTP/1.1 403 Forbidden\r\n\r\n'));
    await new Promise<void>((r) => proxy.listen(0, '127.0.0.1', r));
    const r = await analyzeSite('https://klinik.example.com/', { egress: { upstream: `http://127.0.0.1:${(proxy.address() as { port: number }).port}`, resolve: async () => ['8.8.8.8'] } });
    proxy.close();
    expect(r.status).toBe('unknown');
    expect(r.explanation).toContain('says nothing about the website');
    expect(r.findings.every((f) => f.status === 'unknown')).toBe(true);
  });
});

describe('the background job', { timeout: 90_000 }, () => {
  const ctx = (scope: JobContext['scope'], payload: object): JobContext => ({ id: 'x', kind: 'analyze_site', payload: payload as Record<string, unknown>, scope, attempt: 1, scheduleId: null, progress: async () => {} });
  const o = () => ({ egress: { fixtures: sites.fixtures, upstream: null } });
  // Fixture names are not registrable domains, so the address is written directly instead of through input cleaning.
  const make = (scope: Awaited<ReturnType<typeof makeOrg>>, host: string | null, x: object = {}) =>
    withOrg(scope, async (sql) => {
      const { id } = await createBusiness(sql, scope, { name: `Klinik ${host}`, industry: 'dental', ...x }, { provider: 'manual' });
      if (host) await sql`update businesses set website_url = ${`http://${host}/`} where id = ${id}`;
      return id;
    });

  it('stores the report, pictures, missing contacts and timeline, then rescores', async () => {
    const a = await makeOrg();
    const id = await make(a, 'good.test', { phone: '012-999 8888' });
    const q = await queueAnalysis(a, id);
    expect(await queueAnalysis(a, id)).toMatchObject({ analysisId: q.analysisId, jobId: q.jobId, created: false });
    await run(ctx(a, { businessId: id, analysisId: q.analysisId }), o());
    const b = await withOrg(a, (sql) => getBusiness(sql, id));
    expect(b).toMatchObject({ website_status: 'verified', email: 'hello@sinar.example.my', whatsapp_url: 'https://wa.me/60123456789', phone: '+60 12 999 8888' });
    expect(b.verified_at).toBeTruthy();
    expect(b.digital_maturity).toBeGreaterThan(60);
    expect(b.score_breakdown!.factors.find((f) => f.id === 'mobile')!.value).toBe(0);
    await withOrg(a, async (sql) => {
      const [x] = await sql`select status, site_status, scores, jsonb_array_length(findings) as n from site_analyses where id = ${q.analysisId}`;
      expect(x).toMatchObject({ status: 'done', site_status: 'verified', n: FINDING_IDS.length });
      const files = await sql`select label, storage_key from files where analysis_id = ${q.analysisId}`;
      expect(files).toHaveLength(5);
      expect((await storage.get(files[0]!.storage_key)).length).toBeGreaterThan(500);
      const [src] = await sql`select fields from business_sources where business_id = ${id} and provider = 'website'`;
      expect(src!.fields.filled).toEqual(['email', 'whatsapp_url']);
      expect((await sql`select body from activities where business_id = ${id} and type = 'system'`)[0]!.body).toContain('Website analysed');
    });
    const other = await makeOrg();
    expect(await withOrg(other, (sql) => sql`select id from site_analyses where id = ${q.analysisId}`)).toHaveLength(0);
  });

  it('does not overwrite a confirmed status when our own network was the problem', async () => {
    const a = await makeOrg();
    const id = await make(a, 'good.test');
    await withOrg(a, (sql) => updateBusiness(sql, a, id, { website_status: 'verified' }));
    await run(ctx(a, { businessId: id }), { egress: { upstream: 'http://127.0.0.1:9', resolve: async () => ['8.8.8.8'] } });
    const b = await withOrg(a, (sql) => getBusiness(sql, id));
    expect(b.website_status).toBe('verified');
    expect(b.website_checks!.at(-1)).toMatchObject({ check: 'page_load', result: 'error' });
  });

  it('leaves the status unknown when a business has no address and nothing can be guessed', async () => {
    const a = await makeOrg();
    const id = await withOrg(a, async (sql) => (await createBusiness(sql, a, { name: '牙科诊所' }, { provider: 'manual' })).id);
    expect(await run(ctx(a, { businessId: id }))).toEqual({ analysisId: null, website: 'unknown' });
    const b = await withOrg(a, (sql) => getBusiness(sql, id));
    expect(b.website_status).toBe('unknown');
    expect(b.website_checks!.at(-1)).toMatchObject({ check: 'web_search', result: 'not_run' });
    expect((await system`select count(*)::int as n from site_analyses where business_id = ${id}`)[0]!.n).toBe(0);
  });
});
