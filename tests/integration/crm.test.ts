import { afterAll, describe, expect, it } from 'vitest';
import { can } from '@/lib/permissions';
import type { StageId } from '@/lib/stages';
import { createBusiness, getBusiness, setStage, type BusinessInput } from '@/server/businesses';
import { listActivities, logActivity } from '@/server/crm/activities';
import { bulkUpdate } from '@/server/crm/bulk';
import { createDeal, listDeals, updateDeal, winLead } from '@/server/crm/deals';
import { exportBusinesses } from '@/server/crm/export';
import { attach, removeFile, sniff } from '@/server/crm/files';
import { createFollowUp, listFollowUps, recommendations, updateFollowUp } from '@/server/crm/follow-ups';
import { pipeline } from '@/server/crm/pipeline';
import { listPortfolio, updateProject, createProject } from '@/server/crm/portfolio';
import { bulkBody, portfolioPatch } from '@/server/crm/schemas';
import { closeDb, system, withOrg, type Scope } from '@/server/db';
import { listDuplicates, mergeBusinesses, resolveDuplicate } from '@/server/duplicates';
import { previewImport, readFileRows, runImport } from '@/server/imports';
import { storage } from '@/server/storage';
import { makeOrg } from './helpers';

afterAll(closeDb);
const add = async (o: Scope, input: BusinessInput, stage?: StageId, provider = 'manual') => (await withOrg(o, (sql) => createBusiness(sql, o, input, { provider }, { stage }))).id;
const get = (o: Scope, id: string) => withOrg(o, (sql) => getBusiness(sql, id));
const soon = () => new Date(Date.now() + 864e5).toISOString();

describe('bulk actions', () => {
  it('never touch another organisation, and skip do-not-contact leads on a stage move', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const mine = await add(a, { name: 'Kedai Satu' });
    const blocked = await add(a, { name: 'Restoran Dua' });
    const theirs = await add(b, { name: 'Bengkel Tiga' });
    await withOrg(a, (sql) => setStage(sql, a, blocked, 'dnc'));
    const ids = [mine, blocked, theirs];
    expect(await withOrg(a, (sql) => bulkUpdate(sql, a, { ids, action: 'stage', stage: 'qualified' }))).toMatchObject({ changed: 1, skipped_dnc: 1 });
    expect((await get(a, blocked)).do_not_contact).toBe(true);
    expect(await withOrg(a, (sql) => bulkUpdate(sql, a, { ids, action: 'add_tags', tags: ['Ipoh', 'Priority'] }))).toMatchObject({ changed: 2 });
    expect(await withOrg(a, (sql) => bulkUpdate(sql, a, { ids: [mine], action: 'remove_tags', tags: ['Priority'] }))).toMatchObject({ changed: 1 });
    expect((await get(a, mine)).tags).toEqual(['Ipoh']);
    await expect(withOrg(a, (sql) => bulkUpdate(sql, a, { ids, action: 'assign', assigned_to: b.userId }))).rejects.toThrow('not in your team');
    expect(await withOrg(a, (sql) => bulkUpdate(sql, a, { ids, action: 'delete' }))).toMatchObject({ changed: 2 });
    expect(await get(b, theirs)).toMatchObject({ stage: 'discovered', tags: [] });
  });
  it('need a reason for lost, refuse won, and suppress contacts on do not contact', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Kedai Emas', phone: '012-3334444' });
    const run = (stage: StageId, lost_reason?: string) => withOrg(o, (sql) => bulkUpdate(sql, o, { ids: [id], action: 'stage', stage, lost_reason }));
    await expect(run('lost')).rejects.toThrow('reason');
    await expect(run('won')).rejects.toThrow('one at a time');
    await run('dnc');
    expect(await withOrg(o, (sql) => sql`select kind, value from suppressions`)).toEqual([{ kind: 'phone', value: '+60123334444' }]);
  });
  it('deleting removes stored files as well', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Kedai Fail' });
    await withOrg(o, (sql) => attach(sql, o, { businessId: id }, 'quote.pdf', Buffer.from('%PDF-1.7 test')));
    const { files } = await withOrg(o, (sql) => bulkUpdate(sql, o, { ids: [id], action: 'delete' }));
    expect(files).toHaveLength(1);
    await expect(storage.get(files[0]!)).resolves.toBeTruthy(); // the route deletes objects only after the commit
    await storage.delete(files[0]!);
  });
  it('limits a request to 500 leads and checks delete permission separately', () => {
    const ids = Array.from({ length: 501 }, () => crypto.randomUUID());
    expect(bulkBody.safeParse({ ids, action: 'rescore' }).success).toBe(false);
    expect([can('sales', 'leads.write'), can('sales', 'leads.delete'), can('sales', 'leads.export'), can('viewer', 'leads.import')]).toEqual([true, false, false, false]);
  });
});

describe('activities and follow-ups', () => {
  it('refuse outgoing contact with a do-not-contact business but keep notes and replies', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Klinik Tenang', phone: '05-2221111' });
    await withOrg(o, (sql) => setStage(sql, o, id, 'dnc'));
    const log = (type: 'call' | 'note' | 'email', direction: 'in' | 'out' | null) => withOrg(o, (sql) => logActivity(sql, o, id, { type, direction, body: 'x', outcome: null }));
    await expect(log('call', 'out')).rejects.toThrow('do not contact');
    await expect(withOrg(o, (sql) => createFollowUp(sql, o, { business_id: id, kind: 'call', title: 'Call', due_at: soon() }))).rejects.toThrow('do not contact');
    await log('note', null);
    expect((await log('email', 'in')).suggested_stage).toBeNull();
  });
  it('refuse a lead whose number is on the suppression list even after its stage changed', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Klinik Senyap', phone: '05-2229999' });
    await withOrg(o, (sql) => setStage(sql, o, id, 'dnc'));
    await withOrg(o, (sql) => setStage(sql, o, id, 'qualified'));
    await expect(withOrg(o, (sql) => logActivity(sql, o, id, { type: 'call', direction: 'out', body: null, outcome: null }))).rejects.toThrow('do-not-contact list');
  });
  it('offer a stage after a reply without moving the lead', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Kafe Sembang' }, 'contacted');
    const r = await withOrg(o, (sql) => logActivity(sql, o, id, { type: 'whatsapp', direction: 'in', body: 'Berapa harga?', outcome: null }));
    expect(r.suggested_stage).toBe('replied');
    expect((await get(o, id)).stage).toBe('contacted');
  });
  it('complete with an outcome, log the contact and schedule the next step together', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Kafe Pagi' });
    const f = await withOrg(o, (sql) => createFollowUp(sql, o, { business_id: id, kind: 'call', title: 'First call', due_at: new Date(Date.now() - 1000).toISOString() }));
    expect((await withOrg(o, (sql) => listFollowUps(sql, o, { overdue: true }))).counts).toEqual({ overdue: 1, today: 0 });
    const r = await withOrg(o, (sql) => updateFollowUp(sql, o, f, { done: true, log: true, outcome: 'No answer', next: { kind: 'call', title: 'Second call', due_at: soon() } }));
    expect(r.next_id).toBeTruthy();
    expect((await withOrg(o, (sql) => listActivities(sql, id))).items[0]).toMatchObject({ type: 'call', direction: 'out', outcome: 'No answer', user_name: 'Tester' });
    expect((await withOrg(o, (sql) => listFollowUps(sql, o, { done: false }))).items.map((x) => x.title)).toEqual(['Second call']);
    // A failed next step undoes the completion as well.
    await expect(withOrg(o, (sql) => updateFollowUp(sql, o, r.next_id!, { done: true, log: false, next: { kind: 'call', title: 'x', due_at: soon(), assigned_to: crypto.randomUUID() } }))).rejects.toThrow('team');
    expect((await withOrg(o, (sql) => listFollowUps(sql, o, { done: false }))).items).toHaveLength(1);
  });
  it('recommend from stored activity, and leave out suppressed contacts', async () => {
    const o = await makeOrg();
    const quiet = await add(o, { name: 'Bengkel Sunyi', phone: '05-3111111' }, 'contacted');
    const reached = await add(o, { name: 'Salon Jawab', phone: '05-3222222' }, 'contacted');
    const listed = await add(o, { name: 'Spa Larangan', phone: '05-3333333' }, 'contacted');
    await withOrg(o, async (sql) => {
      for (const [id, outcome] of [[quiet, 'No answer'], [reached, 'Spoke to them'], [listed, null]] as const)
        await sql`insert into activities (org_id, business_id, type, direction, outcome, at) values (${o.orgId}, ${id}, 'call', 'out', ${outcome}, now() - interval '9 days')`;
      await sql`insert into suppressions (org_id, kind, value) values (${o.orgId}, 'phone', '+6053333333')`;
    });
    const r = await withOrg(o, (sql) => recommendations(sql, o));
    expect(Object.fromEntries(r.map((x) => [x.business_name, x.rule]))).toEqual({ 'Bengkel Sunyi': 'no_reply', 'Salon Jawab': 'no_next_step' });
  });
});

describe('deals and pipeline', () => {
  it('winning a lead records the final value, and totals cover more than the cards sent', async () => {
    const o = await makeOrg();
    const a = await add(o, { name: 'Perabot Alpha' }, 'proposal');
    const b = await add(o, { name: 'Hotel Beta' }, 'proposal');
    const d = await withOrg(o, (sql) => createDeal(sql, o, a, { title: 'Website', value: 4000, service: 'website', expected_close: '2027-01-31' }));
    expect(d.expected_close).toBe('2027-01-31');
    await withOrg(o, (sql) => createDeal(sql, o, b, { title: 'Booking', value: 6000 }));
    const [col] = await withOrg(o, (sql) => pipeline(sql, o, { stage: ['proposal'] }, { limit: 1 }));
    expect(col).toMatchObject({ count: 2, value: 10_000 });
    expect(col!.items).toHaveLength(1);
    await withOrg(o, (sql) => winLead(sql, o, a, { deals: [{ id: d.id, value: 3800 }] }));
    expect((await withOrg(o, (sql) => listDeals(sql, a)))[0]).toMatchObject({ status: 'won', value: 3800, closed_at: expect.any(Date) });
    const c = await add(o, { name: 'Kedai Gamma' });
    await expect(withOrg(o, (sql) => winLead(sql, o, c, { deals: [] }))).rejects.toThrow('final deal value');
    expect((await get(o, c)).stage).toBe('discovered');
  });
  it('says how much of a column is sample records', async () => {
    const o = await makeOrg();
    await add(o, { name: 'Perabot Alpha' }, 'proposal');
    const b = await add(o, { name: 'Sample Hotel', is_sample: true }, 'proposal');
    await withOrg(o, (sql) => createDeal(sql, o, b, { title: 'Booking', value: 6000 }));
    const [col] = await withOrg(o, (sql) => pipeline(sql, o, { stage: ['proposal'] }));
    expect(col).toMatchObject({ count: 2, value: 6000, samples: 1, sample_value: 6000 });
  });
  it('closing and reopening one deal keeps closed_at in step', async () => {
    const o = await makeOrg();
    const id = await add(o, { name: 'Perabot Delta' });
    const d = await withOrg(o, (sql) => createDeal(sql, o, id, { title: 'App', value: 9000 }));
    await expect(withOrg(o, (sql) => updateDeal(sql, o, d.id, { status: 'lost' }))).rejects.toThrow('reason');
    expect((await withOrg(o, (sql) => updateDeal(sql, o, d.id, { status: 'won' }))).suggested_stage).toBe('won');
    expect((await withOrg(o, (sql) => updateDeal(sql, o, d.id, { status: 'open' }))).deal).toMatchObject({ status: 'open', closed_at: null });
  });
});

describe('import', () => {
  const csv = [
    'Senarai klinik 2026;;;;;', 'Nama;Telefon;Emel;Laman Web;Negeri;Catatan',
    'Klinik Gigi Suria;05-2411111;hello@suria-dental.my;suria-dental.my;Perak;Kawan Ali',
    'KLINIK GIGI SURIA SDN BHD;05-2411111;;;Perak;', // same business again
    ';05-2422222;;;;', // no name
    'Restoran Maju;tak tahu;bukan emel;tiada;Atlantis;', // invalid everywhere
    '=cmd|calc;012-9998888;;;Selangor;', // hostile name is only text
    ';;;;;'
  ].join('\r\n');
  const map = { name: 0, phone: 1, email: 2, website_url: 3, state: 4, notes: 5 };

  it('previews dirty data, then imports what is usable and reports the rest', async () => {
    const o = await makeOrg();
    await add(o, { name: 'Kedai Lama', phone: '012-9998888' });
    const sheet = await readFileRows('C:\\fakepath\\klinik.csv', Buffer.from(csv));
    const p = await previewImport(o, sheet);
    expect(p.mapping).toEqual(map);
    expect(p).toMatchObject({ filename: 'klinik.csv', total: 5, counts: { ready: 4, no_name: 1, in_file: 1, warnings: 1 } });
    expect(p.rows.find((r) => r.row === 4)?.duplicate).toMatchObject({ row: 3, same: true });
    expect(p.rows.find((r) => r.row === 6)?.warnings.map((w) => w.field)).toEqual(['state', 'phone', 'email']);
    const r = await runImport(o, sheet, map, { tags: ['klinik'] });
    expect(r).toMatchObject({ total: 5, created: 3, matched: 1, skipped: 1, errors: [{ row: 5, message: 'No business name.' }] });
    const [suria] = await withOrg(o, (sql) => sql`select id, state, tags from businesses where name_norm = 'klinik gigi suria'`);
    expect(suria).toMatchObject({ state: 'MY-08', tags: ['klinik'] });
    expect((await withOrg(o, (sql) => listActivities(sql, suria!.id))).items.map((a) => a.body)).toEqual(['Kawan Ali']);
    // The same file again updates the same leads, and the preview says so.
    expect((await previewImport(o, sheet)).counts).toMatchObject({ existing: 4, possible: 0 });
    expect(await runImport(o, sheet, map)).toMatchObject({ created: 0, matched: 4, skipped: 1 });
    expect((await withOrg(o, (sql) => listActivities(sql, suria!.id))).items).toHaveLength(1);
  });
  it('one row the database refuses does not undo its neighbours', async () => {
    const o = await makeOrg();
    // Stands in for any value that passes our checks and that the database still rejects.
    await system`alter table businesses add constraint test_refuse check (name <> 'Kedai Buruk')`;
    try {
      const sheet = await readFileRows('a.csv', Buffer.from('name\nKedai Baik\nKedai Buruk\nKedai Elok\n'));
      expect(await runImport(o, sheet, { name: 0 })).toMatchObject({ created: 2, skipped: 1, errors: [{ row: 3, name: 'Kedai Buruk', message: 'This row could not be saved.' }] });
      expect((await withOrg(o, (sql) => sql`select created, skipped from imports`))[0]).toEqual({ created: 2, skipped: 1 });
    } finally {
      await system`alter table businesses drop constraint test_refuse`;
    }
  });
  it('stores a name cut in the middle of an emoji', async () => {
    const o = await makeOrg();
    const r = await runImport(o, await readFileRows('a.csv', Buffer.from(`name\n${'a'.repeat(299)}😀\n`)), { name: 0 });
    expect(r).toMatchObject({ created: 1, warnings: 1 });
  });
  it('files leads that are on the do-not-contact list as such', async () => {
    const o = await makeOrg();
    await withOrg(o, (sql) => sql`insert into suppressions (org_id, kind, value) values (${o.orgId}, 'phone', '+6052433333')`);
    const r = await runImport(o, await readFileRows('a.csv', Buffer.from('name,phone\nKlinik Baru,05-2433333')), { name: 0, phone: 1 });
    expect(r).toMatchObject({ created: 1, suppressed: 1 });
  });
  it('reads Excel’s Chinese encoding, UTF-8 with a mark, and refuses other files', async () => {
    const gbk = Buffer.concat([Buffer.from([0xc3, 0xfb, 0xb3, 0xc6]), Buffer.from(',phone\n'), Buffer.from([0xb2, 0xcd, 0xcc, 0xfc]), Buffer.from(',052411111')]); // 名称 / 餐厅
    expect(await readFileRows('a.csv', gbk)).toMatchObject({ encoding: 'GB18030 (Chinese)', headers: ['名称', 'phone'], rows: [{ row: 2, cells: ['餐厅', '052411111'] }] });
    expect((await readFileRows('a.csv', Buffer.from('name\nCaf\xe9 Kita', 'latin1'))).rows[0]!.cells[0]).toBe('Café Kita');
    expect((await readFileRows('a.csv', Buffer.from('\uFEFFname,phone\nA,1'))).headers[0]).toBe('name');
    await expect(readFileRows('a.xls', Buffer.from('d0cf11e0a1b11ae1', 'hex'))).rejects.toThrow('.xls');
    await expect(readFileRows('a.csv', Buffer.from([1, 0, 2, 0, 3]))).rejects.toThrow('not a CSV');
    await expect(readFileRows('a.csv', Buffer.from(`name\n${'x\n'.repeat(5001)}`))).rejects.toThrow('5,000');
  });
});

it('export leaves out Google Places records, says how many, and disarms formulas', async () => {
  const o = await makeOrg('manager');
  await add(o, { name: '=HYPERLINK("http://evil","Kedai")', phone: '05-2444444' });
  await add(o, { name: 'Rahsia Google' }, undefined, 'google_places');
  const r = await withOrg(o, (sql) => exportBusinesses(sql, o, {}));
  expect(r).toMatchObject({ rows: 1, omitted: 1 });
  expect(r.csv).not.toContain('Rahsia Google');
  expect(r.csv).toContain(`"'=HYPERLINK(""http://evil"",""Kedai"")"`);
  expect(await withOrg(o, (sql) => sql`select meta->>'omitted' as omitted from audit_logs where action = 'leads.exported'`)).toEqual([{ omitted: '1' }]);
});

describe('duplicates', () => {
  async function pair(o: Scope) {
    // Similar name and postcode only: too uncertain to join without a person.
    const a = await add(o, { name: 'Klinik Pergigian Mutiara', postcode: '31400', tags: ['a'], socials: ['https://facebook.com/mutiara'] });
    const b = await add(o, { name: 'Klinik Pergigian Mutiara Indah', postcode: '31400', phone: '05-5411111', website_url: 'mutiara.my', tags: ['b'], socials: ['https://instagram.com/mutiara'] }, 'interested', 'overture');
    return { a, b };
  }
  it('merging moves history, fills gaps and keeps the further stage', async () => {
    const o = await makeOrg();
    const { a, b } = await pair(o);
    const { items, total } = await withOrg(o, (sql) => listDuplicates(sql));
    expect(total).toBe(1);
    expect([items[0]!.a.id, items[0]!.b.id].sort()).toEqual([a, b].sort());
    await withOrg(o, async (sql) => {
      await createDeal(sql, o, b, { title: 'Site', value: 3000 });
      await createFollowUp(sql, o, { business_id: b, kind: 'call', title: 'Call', due_at: soon() });
      await logActivity(sql, o, b, { type: 'call', direction: 'out', outcome: null, body: null });
      await sql`insert into message_drafts (org_id, business_id, channel, language, tone, body) values (${o.orgId}, ${b}, 'email', 'en', 'friendly', 'x')`;
      const [s] = await sql`insert into site_analyses (org_id, business_id, url) values (${o.orgId}, ${b}, 'https://mutiara.my') returning id`;
      await sql`insert into concepts (org_id, business_id, title, direction, content) values (${o.orgId}, ${b}, 'x', 'x', '{}')`;
      await sql`insert into files (org_id, business_id, analysis_id, kind, name, mime, size, storage_key) values (${o.orgId}, ${b}, ${s!.id}, 'screenshot', 'x', 'image/png', 1, ${crypto.randomUUID()})`;
    });
    await withOrg(o, (sql) => mergeBusinesses(sql, o, a, b));
    expect(await get(o, a)).toMatchObject({ name: 'Klinik Pergigian Mutiara', trading_name: 'Klinik Pergigian Mutiara Indah', stage: 'interested', website_domain: 'mutiara.my', tags: ['a', 'b'], open_value: 3000 });
    expect((await get(o, a)).socials).toHaveLength(2);
    for (const t of ['business_sources', 'activities', 'deals', 'follow_ups', 'message_drafts', 'site_analyses', 'concepts', 'files'])
      expect((await withOrg(o, (sql) => sql`select count(*)::int as n from ${sql(t)} where business_id = ${b}`))[0]!.n, t).toBe(0);
    expect((await withOrg(o, (sql) => listDuplicates(sql))).total).toBe(0);
    // A later delivery from the merged source reaches the kept record.
    await expect(withOrg(o, (sql) => mergeBusinesses(sql, o, a, b))).rejects.toThrow('already merged');
  });
  it('do not contact survives a merge from either side and covers both sets of contacts', async () => {
    const o = await makeOrg();
    const { a, b } = await pair(o);
    await withOrg(o, (sql) => createFollowUp(sql, o, { business_id: b, kind: 'call', title: 'Call', due_at: soon() }));
    await withOrg(o, (sql) => setStage(sql, o, a, 'dnc'));
    await withOrg(o, (sql) => mergeBusinesses(sql, o, b, a));
    expect(await get(o, b)).toMatchObject({ stage: 'dnc', do_not_contact: true });
    expect((await withOrg(o, (sql) => sql`select value from suppressions order by value`)).map((r) => r.value)).toEqual(['+6055411111', 'mutiara.my']);
    expect((await withOrg(o, (sql) => listFollowUps(sql, o, { done: false }))).items).toHaveLength(0);
  });
  it('cannot merge across organisations, nor samples into real records', async () => {
    const [o, x] = [await makeOrg(), await makeOrg()];
    const a = await add(o, { name: 'Kedai Milik Kita' });
    const foreign = await add(x, { name: 'Kedai Milik Orang' });
    const sample = await add(o, { name: 'Contoh Sahaja', is_sample: true });
    await expect(withOrg(o, (sql) => mergeBusinesses(sql, o, a, foreign))).rejects.toThrow('not found');
    await expect(withOrg(o, (sql) => mergeBusinesses(sql, o, a, sample))).rejects.toThrow('Sample');
  });
  it('a pair marked as different stays closed', async () => {
    const o = await makeOrg();
    const { a, b } = await pair(o);
    await withOrg(o, (sql) => resolveDuplicate(sql, o, b, a, 'distinct'));
    expect((await withOrg(o, (sql) => listDuplicates(sql))).total).toBe(0);
  });
});

describe('files and portfolio', () => {
  it('decides file types from content', () => {
    expect(sniff(Buffer.from('<html><script>'), 'photo.png')).toBeNull();
    expect(sniff(Buffer.from('<svg onload=x>'), 'a.svg')).toBeNull();
    expect(sniff(Buffer.from('PK\x03\x04 [Content_Types].xml word/ vbaProject.bin'), 'a.docx')).toBeNull();
    expect(sniff(Buffer.from('PK\x03\x04 [Content_Types].xml xl/workbook.xml'), 'a.xlsx')).toContain('spreadsheet');
    expect(sniff(Buffer.from('a,b'), 'a.csv')).toBe('text/csv');
  });
  it('keeps files inside the organisation', async () => {
    const [o, x] = [await makeOrg(), await makeOrg()];
    const id = await add(o, { name: 'Kedai Dokumen' });
    const f = await withOrg(o, (sql) => attach(sql, o, { businessId: id }, 'a.pdf', Buffer.from('%PDF-1.7')));
    await expect(withOrg(x, (sql) => attach(sql, x, { businessId: id }, 'a.pdf', Buffer.from('%PDF-1.7')))).rejects.toThrow('not found');
    await expect(withOrg(x, (sql) => removeFile(sql, x, f, () => true))).rejects.toThrow('not found');
    await storage.delete(await withOrg(o, (sql) => removeFile(sql, o, f, () => true)));
  });
  it('a case study needs permission, and an update leaves other fields alone', async () => {
    const o = await makeOrg();
    const id = await withOrg(o, (sql) => createProject(sql, o, { name: 'Projek', services: ['website'], case_study: 'Text' } as never));
    const patch = (p: object) => withOrg(o, (sql) => updateProject(sql, o, id, portfolioPatch.parse(p)));
    await expect(patch({ case_study_approved: true })).rejects.toThrow('agreed');
    await patch({ permission: 'granted', case_study_approved: true });
    await patch({ permission: 'declined' });
    expect((await withOrg(o, (sql) => listPortfolio(sql, id)))[0]).toMatchObject({ permission: 'declined', case_study_approved: false, services: ['website'], case_study: 'Text' });
  });
});
