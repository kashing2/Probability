import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, describe, expect, it, vi } from 'vitest';
import { NextRequest } from 'next/server';
import { GET as publicPage } from '@/app/p/[token]/route';
import { createBusiness, setStage } from '@/server/businesses';
import { buildBrief, sendToFactory, signature } from '@/server/concepts/factory';
import { createLink, listLinks, revokeLink } from '@/server/concepts/links';
import { conceptDetail, createConcept, deleteConcept, duplicateConcept, listConcepts, loadPage, updateConcept } from '@/server/concepts/service';
import { closeDb, system, withOrg, type Scope } from '@/server/db';
import { storage } from '@/server/storage';
import { conceptExport } from '@/worker/handlers/concept-export';
import { conceptScreenshots } from '@/worker/handlers/concept-screenshots';
import { makeOrg } from './helpers';

afterAll(closeDb);
const business = (s: Scope, o = {}) => withOrg(s, async (sql) => (await createBusiness(sql, s, { name: 'Klinik Pergigian Contoh Sdn. Bhd.', industry: 'dental', city: 'Ipoh', state: 'MY-08', address: '12, Jalan Contoh', phone: '05-200 0000', ...o }, { provider: 'manual' })).id);
const make = async (s: Scope, o = {}) => createConcept(s, { businessId: await business(s, o), language: 'en' });
const visit = (url: string, ua = 'Mozilla/5.0') => { const token = url.split('/p/')[1]!; return publicPage(new NextRequest(url, { headers: { 'user-agent': ua } }), { params: Promise.resolve({ token }) }); };

describe('website concepts', () => {
  it('goes from a business to an edited concept', async () => {
    const s = await makeOrg();
    const { id, engine } = await make(s);
    expect(engine).toBe('rules');
    const d = await withOrg(s, (sql) => conceptDetail(sql, id));
    expect(d.concept.direction).toBe('clear');
    expect([d.edited, d.claims, d.site]).toEqual([false, [], null]);

    const content = { ...d.concept.content, hero: { ...d.concept.content.hero, title: 'Open since 1990' } };
    await withOrg(s, (sql) => updateConcept(sql, s, id, { content }));
    const after = await withOrg(s, (sql) => conceptDetail(sql, id));
    expect(after.edited).toBe(true);
    expect(after.claims).toMatchObject([{ path: 'hero.title', what: 'a number' }]);
    expect((await loadPage(s, id, 'preview')).html).toContain('Open since 1990');
    await expect(withOrg(s, (sql) => updateConcept(sql, s, id, { content: { ...content, hero: { ...content.hero, title: ' ' } } }))).rejects.toMatchObject({ status: 400, details: [{ path: 'hero.title' }] });

    // A new direction keeps the words. A new language starts from the trade wording in that language.
    const copy = await withOrg(s, (sql) => duplicateConcept(sql, s, id, { direction: 'nocturne' }));
    const c = await withOrg(s, (sql) => conceptDetail(sql, copy.id));
    expect([c.concept.direction, c.concept.content.hero.title]).toEqual(['nocturne', 'Open since 1990']);
    await withOrg(s, (sql) => updateConcept(sql, s, copy.id, { language: 'zh' }));
    expect((await loadPage(s, copy.id, 'public')).html).toMatch(/<html lang="zh/);
    expect((await withOrg(s, (sql) => listConcepts(sql, { limit: 10, offset: 0 }))).total).toBe(2);
  });

  it('always shows the facts as they are in the record now', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    await withOrg(s, (sql) => sql`update businesses set phone = '+60 5-299 9999' where id = (select business_id from concepts where id = ${id})`);
    const { html } = await loadPage(s, id, 'public');
    expect(html).toContain('+60 5-299 9999');
    expect(html).not.toContain('200 0000');
  });

  it('opens a shared link until it expires or is turned off, and gives the same answer afterwards as for an address that never existed', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    const link = await withOrg(s, (sql) => createLink(sql, s, id, { days: 7 }));
    const token = link.url.split('/p/')[1]!;
    const [stored] = await system`select token_hash from concept_links where id = ${link.id}`;
    expect(stored!.token_hash).not.toContain(token);

    const ok = await visit(link.url);
    expect(ok.status).toBe(200);
    expect(await ok.text()).toContain('Not the website of Klinik Pergigian Contoh Sdn. Bhd.');
    expect(ok.headers.get('x-robots-tag')).toContain('noindex');
    expect(ok.headers.get('content-security-policy')).toContain("frame-ancestors 'none'");
    expect(ok.headers.get('set-cookie')).toBeNull();
    await visit(link.url, 'WhatsApp/2.23'); // draws a link preview, which is not a person looking
    expect((await withOrg(s, (sql) => listLinks(sql, id)))[0]).toMatchObject({ views: 1, status: 'active' });

    const never = await (await visit('http://localhost/p/' + 'x'.repeat(43))).text();
    await system`update concept_links set expires_at = now() - interval '1 second' where id = ${link.id}`;
    const expired = await visit(link.url);
    expect([expired.status, await expired.text()]).toEqual([404, never]);

    const second = await withOrg(s, (sql) => createLink(sql, s, id, { days: 7 }));
    await withOrg(s, (sql) => revokeLink(sql, s, id, second.id));
    const revoked = await visit(second.url);
    expect([revoked.status, await revoked.text()]).toEqual([404, never]);
  });

  it('does not share a concept with a business that asked not to be contacted', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    await withOrg(s, (sql) => sql`update businesses set do_not_contact = true`);
    await expect(withOrg(s, (sql) => createLink(sql, s, id, { days: 7 }))).rejects.toMatchObject({ status: 409 });
  });

  it('turns off links that were already shared when a business asks not to be contacted', async () => {
    const s = await makeOrg();
    const businessId = await business(s);
    const { id } = await createConcept(s, { businessId, language: 'en' });
    const { url } = await withOrg(s, (sql) => createLink(sql, s, id, { days: 7 }));
    expect((await visit(url)).status).toBe(200);
    await withOrg(s, (sql) => setStage(sql, s, businessId, 'dnc'));
    expect((await visit(url)).status).toBe(404);
  });
  it('keeps concepts and links inside their organisation', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const { id } = await make(a);
    const link = await withOrg(a, (sql) => createLink(sql, a, id, { days: 7 }));
    const gone = { status: 404 };
    await expect(withOrg(b, (sql) => conceptDetail(sql, id))).rejects.toMatchObject(gone);
    await expect(loadPage(b, id, 'preview')).rejects.toMatchObject(gone);
    await expect(withOrg(b, (sql) => updateConcept(sql, b, id, { title: 'x' }))).rejects.toMatchObject(gone);
    await expect(withOrg(b, (sql) => createLink(sql, b, id, { days: 7 }))).rejects.toMatchObject(gone);
    await expect(withOrg(b, (sql) => revokeLink(sql, b, id, link.id))).rejects.toMatchObject(gone);
    await expect(withOrg(b, (sql) => buildBrief(sql, b, id))).rejects.toMatchObject(gone);
    await expect(deleteConcept(b, id)).rejects.toMatchObject(gone);
    expect(await withOrg(b, (sql) => listLinks(sql, id))).toHaveLength(0);
    expect((await visit(link.url)).status).toBe(200);
  });
});

describe('files made from a concept', { timeout: 90_000 }, () => {
  it('makes pictures and a presentation, replaces older ones, and removes them with the concept', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    const ctx = (kind: string) => ({ id: 'x', kind, payload: { conceptId: id }, scope: s, attempt: 1, scheduleId: null, progress: async () => {} });
    await conceptScreenshots(ctx('concept_screenshots'));
    await conceptScreenshots(ctx('concept_screenshots'));
    await conceptExport(ctx('concept_export'));
    const files = await withOrg(s, (sql) => sql`select label, storage_key, width from files where concept_id = ${id} order by label`);
    expect(files.map((f) => f.label)).toEqual(['desktop', 'desktop-full', 'html', 'mobile', 'mobile-full', 'presentation']);
    expect((await storage.get(files.find((f) => f.label === 'presentation')!.storage_key)).subarray(0, 5).toString()).toBe('%PDF-');
    expect(files.find((f) => f.label === 'mobile-full')!.width).toBe(390);
    await deleteConcept(s, id);
    for (const f of files) await expect(storage.get(f.storage_key)).rejects.toThrow();
  });
});

describe('KODE FACTORY', () => {
  it('describes the build without inventing anything, and lists what the owner must confirm', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    const b = await withOrg(s, (sql) => buildBrief(sql, s, id));
    expect(b).toMatchObject({ kind: 'kode-scout.build-brief', version: 1, business: { hours: null, is_sample: false }, site: { direction: { id: 'clear' } }, scope: { currency: 'MYR' } });
    expect(b.to_confirm.map((x) => x.field)).toEqual(expect.arrayContaining(['about.story', 'business.hours', 'site.content']));
    expect(b.observations).toEqual([]);
  });

  it('sends a signed brief when configured, and records nothing when it fails or when the record is a sample', async () => {
    const s = await makeOrg();
    const { id } = await make(s);
    await expect(sendToFactory(s, id)).rejects.toMatchObject({ status: 409 });
    const got: { headers: http.IncomingHttpHeaders; body: string }[] = [];
    let status = 500;
    const server = http.createServer((req, res) => { let body = ''; req.on('data', (d) => (body += d)); req.on('end', () => { got.push({ headers: req.headers, body }); res.writeHead(status, { 'content-type': 'application/json' }); res.end('{"reference":"KF-7"}'); }); });
    await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
    vi.stubEnv('KODE_FACTORY_URL', `http://127.0.0.1:${(server.address() as AddressInfo).port}/briefs`);
    vi.stubEnv('KODE_FACTORY_SECRET', 'stub-secret');
    try {
      const sent = () => withOrg(s, async (sql) => (await conceptDetail(sql, id)).factory);
      await expect(sendToFactory(s, id)).rejects.toMatchObject({ status: 502 });
      expect(await sent()).toEqual({ configured: true, sent: null });
      status = 200;
      expect(await sendToFactory(s, id)).toEqual({ sent: true, reference: 'KF-7' });
      const { headers, body } = got.at(-1)!;
      expect(headers['x-kode-signature']).toBe(signature('stub-secret', String(headers['x-kode-timestamp']), body));
      expect(JSON.parse(body).concept_id).toBe(id);
      expect((await sent()).sent).toMatchObject({ reference: 'KF-7' });
      const sample = await make(s, { name: 'Contoh Lain', phone: null, address: null, is_sample: true });
      await expect(sendToFactory(s, sample.id)).rejects.toMatchObject({ status: 409 });
      expect(got).toHaveLength(2);
    } finally {
      vi.unstubAllEnvs();
      server.close();
    }
  });
});
