import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { createBusiness, getBusiness, orgSettings, setStage } from '@/server/businesses';
import { closeDb, system, withOrg, type Scope } from '@/server/db';
import type { Session } from '@/server/auth';
import { criteriaSchema, discover, saveListings } from '@/server/discovery';
import { createSchedule, listJobs, runSchedule, scheduleBody, updateSchedule, retryJob, cancelJob } from '@/server/automation';
import { analyse } from '@/server/intel/analyst';
import { actOnMessage, draftMessage, editMessage, listMessages } from '@/server/intel/messages';
import { claim, run } from '@/worker/runner';
import { tickSchedules } from '@/worker/scheduler';
import { discoveryRun } from '@/worker/handlers/discovery-run';
import { retention } from '@/worker/handlers/retention';
import { rescoreAll } from '@/worker/handlers/rescore';
import { makeOrg } from './helpers';

afterAll(closeDb);
beforeAll(async () => {
  await system`insert into dataset_syncs (dataset, country, release, status, rows, finished_at) values ('overture', 'MY', 'test', 'succeeded', 6, now())`;
  for (let k = 0; k < 6; k++)
    await system`insert into open_places (id, country, name, name_norm, category, phones, confidence, presence, release, locality, state, geom, source_updated_at)
      values (${`t${k}`}, 'MY', ${`Klinik Gigi Ujian ${k}`}, ${`klinik gigi ujian ${k}`}, 'dentist', ${[`+6055450${300 + k}`]}, 0.9, 'none', 'test', 'Ipoh', 'MY-08', st_setsrid(st_point(${101.09 + k / 50}, 4.6), 4326), now()) on conflict do nothing`;
});
const session = (s: Scope): Session => ({ userId: s.userId!, orgId: s.orgId, role: 'owner', name: 'Kai', email: 'k@example.test', org: { id: s.orgId, name: 'Studio Ujian', currency: 'MYR', timezone: 'Asia/Kuala_Lumpur', country: 'MY', settings: {} } });
const criteria = criteriaSchema.parse({ industries: ['dental'] });
const lead = (o: Scope, extra = {}) => withOrg(o, (sql) => createBusiness(sql, o, { name: 'Klinik Pergigian Sinar', industry: 'dental', phone: '05-545 0286', ...extra }, { provider: 'manual' })).then((r) => r.id);
const body = { channel: 'whatsapp', language: 'en', tone: 'friendly', include_project: false } as const;

describe('discovery', () => {
  it('saves a listing once, with its source, and then shows it as saved', async () => {
    const o = await makeOrg();
    const r = await discover(o, 'overture', criteria, { limit: 50, offset: 0 });
    expect(r.items.length).toBe(6);
    const first = await saveListings(o, 'overture', ['t0', 't1'], {});
    expect(first).toMatchObject({ created: 2, matched: 0 });
    expect(await saveListings(o, 'overture', ['t0'], {})).toMatchObject({ created: 0, matched: 1 });
    const b = await withOrg(o, (sql) => getBusiness(sql, first.items[0]!.id));
    expect(b.website_status).toBe('unknown'); // The listing shows none. That is not proof.
    expect((await discover(o, 'overture', criteria, { limit: 50, offset: 0 })).items.filter((i) => i.saved_as)).toHaveLength(2);
    expect((await discover(await makeOrg(), 'overture', criteria, { limit: 50, offset: 0 })).items.filter((i) => i.saved_as)).toHaveLength(0);
  });
});

describe('analyst and message drafts', () => {
  it('writes a report from the record without any AI key', async () => {
    const o = await makeOrg();
    const r = await analyse(o, await lead(o));
    expect(r.engine).toBe('rules');
    expect(r.content.observed.length).toBeGreaterThan(0);
  });
  it('needs approval before a message counts as sent, and editing withdraws it', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    const m = await draftMessage(o, session(o), id, body);
    await expect(withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'sent'))).rejects.toThrow(/Approve/);
    await withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'approve'));
    await withOrg(o, (sql) => editMessage(sql, o, m.id, { body: 'Changed text' }));
    await expect(withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'sent'))).rejects.toThrow(/Approve/);
    await withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'approve'));
    await withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'sent'));
    expect((await withOrg(o, (sql) => getBusiness(sql, id))).stage).toBe('contacted');
    // The waiting time starts, so a second one cannot be approved right away.
    const again = await draftMessage(o, session(o), id, body);
    await expect(withOrg(o, (sql) => actOnMessage(sql, o, again.id, 'approve'))).rejects.toThrow(/Last contacted/);
  });
  it('stops everything for a business that asked not to be contacted, also under another name', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    const m = await draftMessage(o, session(o), id, body);
    await withOrg(o, (sql) => setStage(sql, o, id, 'dnc'));
    await expect(withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'approve'))).rejects.toThrow();
    await expect(draftMessage(o, session(o), id, body)).rejects.toThrow(/Do Not Contact/i);
    const other = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Sinar Dental Group', phone: '05-545 0286', city: 'Taiping' }, { provider: 'manual' }));
    if (other.id !== id) {
      const b = await withOrg(o, (sql) => getBusiness(sql, other.id));
      expect(b.do_not_contact).toBe(true);
    }
  });
  it('refuses links that are not our own private concepts', async () => {
    const o = await makeOrg();
    await expect(draftMessage(o, session(o), await lead(o), { ...body, concept_url: 'https://evil.example/p/x' })).rejects.toThrow(/private concept link/);
  });
  it('never approves a message to sample data', async () => {
    const o = await makeOrg();
    const id = await withOrg(o, (sql) => createBusiness(sql, o, { name: 'Contoh', phone: '05-545 0999', is_sample: true }, { provider: 'sample' })).then((r) => r.id);
    const m = await draftMessage(o, session(o), id, body);
    await expect(withOrg(o, (sql) => actOnMessage(sql, o, m.id, 'approve'))).rejects.toThrow(/sample data/);
    expect(await withOrg(o, (sql) => listMessages(sql, o, id))).toBeTruthy();
  });
});

describe('automation', () => {
  const make = async (o: Scope, extra = {}) => (await withOrg(o, (sql) => createSchedule(sql, o, scheduleBody.parse({ name: 'Pagi', cron: '0 8 * * *', config: { criteria: { industries: ['dental'] }, maxNew: 2, maxAnalyses: 0, ...extra } }), 'Asia/Kuala_Lumpur')))!.id as string;
  const work = async () => { const j = await claim(['discovery_run']); if (!j) return null; await run(j, discoveryRun); return j.id; };
  it('saves up to its limit, never the same business twice, and reports what it did', async () => {
    const o = await makeOrg();
    const id = await make(o);
    for (const total of [2, 4, 6, 6]) {
      const a = await runSchedule(o, id);
      expect((await runSchedule(o, id)).jobId).toBe(a.jobId); // Asking twice does not run twice.
      await work();
      const [n] = await withOrg(o, (sql) => sql`select count(*)::int as n from businesses`);
      expect(n!.n).toBe(total);
    }
    const reports = await withOrg(o, (sql) => sql`select content from daily_reports order by created_at`);
    expect(reports.map((r) => r.content.created)).toEqual([2, 2, 2, 0]);
    expect(reports[3]!.content.notes.join()).toMatch(/already in your database/);
  });
  it('queues due schedules once and skips paused ones', async () => {
    const o = await makeOrg();
    const [a, b] = [await make(o), await make(o)];
    await withOrg(o, (sql) => updateSchedule(sql, o, b, { enabled: false }));
    await system`update schedules set next_run_at = now() - interval '1 minute' where id in ${system([a, b])} and enabled`;
    await tickSchedules();
    await tickSchedules();
    const jobs = await withOrg(o, (sql) => listJobs(sql, { limit: 10 }));
    expect(jobs.items.map((j) => j.kind)).toEqual(['discovery_run']);
    await withOrg(o, (sql) => cancelJob(sql, o, jobs.items[0]!.id));
    expect(await work()).toBeNull();
    await retryJob(o, jobs.items[0]!.id);
    expect(await work()).toBeTruthy();
  });
  it('cannot cancel another workspace’s job', async () => {
    const [o, x] = [await makeOrg(), await makeOrg()];
    const { jobId } = await runSchedule(o, await make(o));
    await expect(withOrg(x, (sql) => cancelJob(sql, x, jobId!))).rejects.toThrow(/not found/i);
    await withOrg(o, (sql) => cancelJob(sql, o, jobId!));
  });
  const ctx = (scope: Scope | null) => ({ id: '', kind: '', payload: {}, attempt: 1, scheduleId: null, scope, progress: async () => {} });
  it('clean-up removes untouched leads only, and only when asked to', async () => {
    const o = await makeOrg('owner', { retention: { untouchedDays: 30 } }), keep = await makeOrg();
    const [idle, worked] = [await lead(o), await lead(o, { name: 'Kedai Bunga Ros', phone: '05-545 0111' })];
    const other = await lead(keep);
    await withOrg(o, (sql) => sql`insert into activities (org_id, business_id, type, body) values (${o.orgId}, ${worked}, 'note', 'Called')`);
    await system`update businesses set discovered_at = now() - interval '60 days' where id in ${system([idle, worked, other])}`;
    await retention(ctx(null));
    expect((await system`select id from businesses where id in ${system([idle, worked, other])}`).map((r) => r.id).sort()).toEqual([worked, other].sort());
  });
  it('updates scores after the weights change', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    const before = (await withOrg(o, (sql) => getBusiness(sql, id))).opportunity_score;
    await system`update organizations set settings = ${system.json({ weights: { missing_website: 100, active: 0, fit: 0, contact: 0, freshness: 0, booking: 0 } })} where id = ${o.orgId}`;
    expect((await withOrg(o, (sql) => orgSettings(sql, o))).weights.missing_website).toBe(100);
    await rescoreAll(ctx(o));
    expect((await withOrg(o, (sql) => getBusiness(sql, id))).opportunity_score).not.toBe(before);
  });
});

describe('a connected model', () => {
  const connect = (reply: object, usage: object) => {
    for (const [k, v] of Object.entries({ AI_PROVIDER: 'gemini', AI_API_KEY: 'test', AI_MODEL: '', AI_PRICE_INPUT_PER_MTOK: '', AI_PRICE_OUTPUT_PER_MTOK: '' })) vi.stubEnv(k, v);
    const call = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ model: 'gemini-3.5-flash-lite', choices: [{ message: { content: JSON.stringify(reply) } }], usage }));
    vi.stubGlobal('fetch', call);
    return call;
  };
  const report = { summary: 'A dental clinic.', presence: 'Listed.', observed: [], assumptions: [], opportunities: [], approach: 'Call.', questions: [] };
  const spent = (o: Scope) => withOrg(o, async (sql) => (await sql`select coalesce(sum(cost_usd), 0)::float8 as usd from usage_events`)[0]!.usd as number);

  it('counts hidden thinking as output, and is not called once the budget is used up', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    try {
      const call = connect(report, { prompt_tokens: 1000, completion_tokens: 100, total_tokens: 401_100 });
      expect((await analyse(o, id)).engine).toBe('gemini');
      expect(await spent(o)).toBeCloseTo((1000 * 0.3 + 400_100 * 2.5) / 1e6, 6);
      await system`update organizations set settings = ${system.json({ ai: { monthlyBudgetUsd: 1 } })} where id = ${o.orgId}`;
      expect((await analyse(o, id)).engine).toBe('rules');
      expect(call).toHaveBeenCalledTimes(1);
    } finally { vi.unstubAllEnvs(); vi.unstubAllGlobals(); }
  });
  it('says so when the key is wrong, and still writes the draft', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    try {
      connect(report, {});
      vi.stubGlobal('fetch', async () => new Response('[{"error":{"code":400,"message":"Please pass a valid API key"}}]', { status: 400 }));
      const m = await draftMessage(o, session(o), id, body);
      expect(m.engine).toBe('rules');
      expect(m.note).toContain('rejected the API key');
    } finally { vi.unstubAllEnvs(); vi.unstubAllGlobals(); }
  });
  it('never uses a first message that leaves out the way to say no', async () => {
    const o = await makeOrg();
    const id = await lead(o);
    try {
      connect({ subject: null, body: 'Hi, Kai here from Studio Ujian. Want a website?', evidence: [] }, { prompt_tokens: 10, completion_tokens: 10, total_tokens: 20 });
      const m = await draftMessage(o, session(o), id, body);
      expect(m.engine).toBe('rules');
      expect(m.note).toContain('opt-out');
    } finally { vi.unstubAllEnvs(); vi.unstubAllGlobals(); }
  });
});
