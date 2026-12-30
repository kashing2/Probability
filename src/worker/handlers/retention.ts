import { audit } from '@/server/audit';
import { readSettings } from '@/lib/settings';
import { system, withOrg } from '@/server/db';
import { storage } from '@/server/storage';
import type { JobHandler } from '../types';

/** Screenshots are kept for the newest few checks of each website. The findings of older checks stay. */
const KEEP_SHOTS = 3;

/** Daily clean-up: records past their source's retention limit, unused leads, old logs, sessions and pictures. */
export const retention: JobHandler = async (ctx) => {
  const done = { expired: 0, untouched: 0, files: 0, audit: 0 };
  const orgs = await system`select id, settings from organizations`;
  for (const [k, o] of orgs.entries()) {
    await ctx.progress('Cleaning up', k, orgs.length);
    const scope = { orgId: o.id as string, userId: null };
    const { retention: r } = readSettings(o.settings);
    const keys = await withOrg(scope, async (sql) => {
      // Nobody has worked on these: still at the first stage, unassigned, with no notes, deals, follow-ups, drafts or concepts.
      const idle = sql`b.stage = 'discovered' and b.assigned_to is null and not b.do_not_contact
        and not exists (select 1 from deals d where d.business_id = b.id) and not exists (select 1 from follow_ups f where f.business_id = b.id)
        and not exists (select 1 from message_drafts m where m.business_id = b.id) and not exists (select 1 from concepts c where c.business_id = b.id)
        and not exists (select 1 from activities a where a.business_id = b.id and a.type <> 'system')`;
      const gone = await sql`select b.id, b.retain_until < now() as expired from businesses b where ${idle} and (b.retain_until < now() ${r.untouchedDays ? sql`or b.discovered_at < now() - make_interval(days => ${r.untouchedDays})` : sql``}) limit 5000`;
      const ids = gone.map((x) => x.id as string);
      const files = await sql`delete from files f where f.business_id = any(${ids}) or f.id in (
          select f2.id from files f2 join (select id, row_number() over (partition by business_id order by created_at desc) as n from site_analyses) a on a.id = f2.analysis_id where f2.kind = 'screenshot' and a.n > ${KEEP_SHOTS}) returning storage_key`;
      if (ids.length) {
        await sql`delete from businesses where id = any(${ids})`;
        await audit(sql, scope, 'retention.deleted', 'business', undefined, { count: ids.length });
      }
      done.expired += gone.filter((x) => x.expired).length;
      done.untouched += gone.filter((x) => !x.expired).length;
      // Provenance that a source only lets us keep for a while. The business itself stays when people have worked on it.
      await sql`delete from business_sources where expires_at < now()`;
      return files.map((f) => f.storage_key as string);
    });
    for (const key of keys) await storage.delete(key);
    done.files += keys.length;
    done.audit += (await system`delete from audit_logs where org_id = ${o.id} and at < now() - make_interval(days => ${r.auditDays})`).count;
  }
  await system`delete from sessions where expires_at < now()`;
  await system`delete from rate_limits where bucket * substring(key from '[0-9]+$')::bigint < extract(epoch from now()) - 86400`;
  await system`delete from invites where expires_at < now() - interval '30 days'`;
  await system`delete from jobs where status in ('succeeded', 'failed', 'cancelled') and finished_at < now() - interval '30 days'`;
  await system`delete from worker_heartbeats where seen_at < now() - interval '1 day'`;
  return done;
};
