import { afterAll, describe, expect, it } from 'vitest';
import { createBusiness, getBusiness, listBusinesses, setStage, updateBusiness } from '@/server/businesses';
import { closeDb, system, withOrg } from '@/server/db';
import { makeOrg } from './helpers';

afterAll(closeDb);
const src = { provider: 'manual' };

describe('tenant isolation', () => {
  it('hides, and refuses to change, another organisation’s records', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const made = await withOrg(a, (sql) => createBusiness(sql, a, { name: 'Klinik Pergigian Sinar' }, src));
    expect((await withOrg(b, (sql) => listBusinesses(sql, b, {}))).total).toBe(0);
    await expect(withOrg(b, (sql) => getBusiness(sql, made.id))).rejects.toThrow('not found');
    expect(await withOrg(b, (sql) => sql`update businesses set name = 'x' where id = ${made.id} returning id`)).toHaveLength(0);
    await expect(withOrg(b, (sql) => sql`insert into businesses (org_id, name, name_norm) values (${a.orgId}, 'x', 'x')`)).rejects.toThrow(/row-level security/);
    // A child row cannot point at another tenant's parent, even with its own org id.
    await expect(withOrg(b, (sql) => sql`insert into activities (org_id, business_id, type) values (${b.orgId}, ${made.id}, 'note')`)).rejects.toThrow(/foreign key/);
  });
  it('looks up similar names in the caller’s workspace only', async () => {
    const [a, b] = [await makeOrg(), await makeOrg()];
    const add = (o: typeof a) => withOrg(o, (sql) => createBusiness(sql, o, { name: 'Klinik Gigi Seri Intan' }, src));
    const [mine, theirs] = [await add(a), await add(b)];
    expect(theirs).toMatchObject({ status: 'created', duplicates: [] });
    const found = await withOrg(a, (sql) => sql`select similar_businesses('klinik gigi seri intan') as id`);
    expect(found.map((r) => r.id)).toEqual([mine.id]);
  });
  it('covers every table that has an org_id', async () => {
    const open = await system`select c.relname from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attname = 'org_id' and not a.attisdropped
      where c.relkind = 'r' and c.relnamespace = 'public'::regnamespace and not c.relrowsecurity and c.relname <> 'sessions'`;
    expect(open.map((r) => r.relname)).toEqual([]);
  });
  it('never lets the application role read password hashes', async () => {
    const a = await makeOrg();
    await expect(withOrg(a, (sql) => sql`select password_hash from users`)).rejects.toThrow(/permission denied/);
  });
});

describe('createBusiness', () => {
  it('attaches a second source instead of duplicating the same shop', async () => {
    const o = await makeOrg();
    const base = { lat: 4.5975, lng: 101.0901, phone: '05-545 0286', postcode: '30000' };
    const first = await withOrg(o, (sql) => createBusiness(sql, o, { ...base, name: 'The Dentists Dental Clinic' }, { provider: 'csv' }));
    const again = await withOrg(o, (sql) => createBusiness(sql, o, { ...base, name: 'THE DENTISTS DENTAL CLINIC SDN BHD', website_url: 'dentists.com.my' }, { provider: 'overture', external_id: 'x1' }));
    expect(again).toMatchObject({ id: first.id, status: 'matched' });
    const b = await withOrg(o, (sql) => getBusiness(sql, first.id));
    expect(b.website_domain).toBe('dentists.com.my');
    expect(await withOrg(o, (sql) => sql`select provider from business_sources where business_id = ${first.id}`)).toHaveLength(2);
  });
  it('keeps branches apart', async () => {
    const o = await makeOrg();
    const a = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Klinik Gigi Bintang', website_url: 'https://bintang.com.my', lat: 4.6, lng: 101.09, phone: '05-2541111' }, src));
    const b = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Klinik Gigi Bintang', website_url: 'https://bintang.com.my', lat: 3.14, lng: 101.69, phone: '03-21441111' }, src));
    expect(b.status).toBe('created');
    expect(b.id).not.toBe(a.id);
    expect(b.duplicates[0]?.branch).toBe(true);
  });
  it('does not treat a Facebook page as a website, and drops invalid contacts', async () => {
    const o = await makeOrg();
    const r = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Kedai Bunga Melur', website_url: 'https://www.facebook.com/melur', email: 'not-an-email', phone: '12' }, src));
    const b = await withOrg(o, (sql) => getBusiness(sql, r.id));
    expect(b).toMatchObject({ website_url: null, email: null, phone: null, website_status: 'unknown', industry: null });
    expect(b.socials).toEqual([{ network: 'facebook', url: 'https://www.facebook.com/melur' }]);
  });
});

describe('stages', () => {
  it('do-not-contact suppresses the contact details and blocks them for later records', async () => {
    const o = await makeOrg();
    const { id } = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Restoran Seri Pagi', phone: '012-345 6789' }, src));
    await withOrg(o, (sql) => setStage(sql, o, id, 'dnc'));
    expect(await withOrg(o, (sql) => getBusiness(sql, id))).toMatchObject({ stage: 'dnc', do_not_contact: true });
    const other = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Completely Different Trading', phone: '+60123456789' }, src));
    expect(await withOrg(o, (sql) => getBusiness(sql, other.id))).toMatchObject({ stage: 'dnc', do_not_contact: true });
  });
  it('takes contact details off the list only when asked, and never those another do-not-contact lead shares', async () => {
    const o = await makeOrg();
    const add = async (name: string, email: string) => (await withOrg(o, (sql) => createBusiness(sql, o, { name, phone: '03-7725 1188', email }, src))).id;
    const [a, b] = [await add('Klinik Haiwan Satu', 'satu@klinikhaiwan.test'), await add('Percetakan Dua Warna', 'dua@percetakan.test')];
    for (const id of [a, b]) await withOrg(o, (sql) => setStage(sql, o, id, 'dnc'));
    const listed = async () => (await withOrg(o, (sql) => sql`select value from suppressions order by value`)).map((r) => r.value);
    const all = ['+60377251188', 'dua@percetakan.test', 'satu@klinikhaiwan.test'];
    await withOrg(o, (sql) => setStage(sql, o, a, 'qualified'));
    expect(await listed()).toEqual(all);
    await withOrg(o, (sql) => setStage(sql, o, a, 'dnc'));
    await withOrg(o, (sql) => setStage(sql, o, a, 'qualified', { clearContacts: true }));
    expect(await listed()).toEqual(['+60377251188', 'dua@percetakan.test']);
  });
  it('needs a reason for lost, and closes open deals', async () => {
    const o = await makeOrg();
    const { id } = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Kedai Perabot Jaya' }, src));
    await withOrg(o, (sql) => sql`insert into deals (org_id, business_id, title, value) values (${o.orgId}, ${id}, 'Website', 4500)`);
    await expect(withOrg(o, (sql) => setStage(sql, o, id, 'lost'))).rejects.toThrow('reason');
    await withOrg(o, (sql) => setStage(sql, o, id, 'lost', { lostReason: 'Price' }));
    expect(await withOrg(o, (sql) => sql`select status, lost_reason from deals where business_id = ${id}`)).toEqual([{ status: 'lost', lost_reason: 'Price' }]);
  });
});

it('a person confirming that no website exists raises the score', async () => {
  const o = await makeOrg();
  const { id } = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Klinik Pergigian Harapan', phone: '05-2551234' }, src));
  const before = await withOrg(o, (sql) => getBusiness(sql, id));
  expect(before.industry).toBe('dental');
  await withOrg(o, (sql) => updateBusiness(sql, o, id, { website_status: 'not_found' }));
  const after = await withOrg(o, (sql) => getBusiness(sql, id));
  expect(after.opportunity_score!).toBeGreaterThan(before.opportunity_score!);
  expect(after.score_confidence!).toBeGreaterThan(before.score_confidence!);
});
