/**
 * Adds clearly labelled sample leads for trying the interface out. They are invented, carry the "Sample" badge,
 * are left out of every statistic, and messages to them cannot be approved. No phone numbers: a made-up one could be somebody's.
 *   npm run seed:sample                    into the oldest workspace
 *   npm run seed:sample -- --org=<id>
 *   npm run seed:sample -- --remove        take them out again
 */
export {};
try {
  process.loadEnvFile('.env');
} catch {}
const { closeDb, system, withOrg } = await import('../src/server/db');
const { createBusiness, setStage } = await import('../src/server/businesses');
const arg = (k: string) => process.argv.find((a) => a.startsWith(`--${k}=`))?.split('=')[1];

const [org] = arg('org') ? await system`select id, name from organizations where id = ${arg('org')!}` : await system`select id, name from organizations order by created_at limit 1`;
if (!org) {
  console.error('No workspace found. Create an account first.');
  process.exit(1);
}
const scope = { orgId: org.id as string, userId: null };

if (process.argv.includes('--remove')) {
  const gone = await withOrg(scope, (sql) => sql`delete from businesses where is_sample returning id`);
  console.log(`Removed ${gone.length} sample leads from ${org.name}.`);
} else {
  const rows = [
    ['Sample Dental Clinic', 'dental', 'MY-08', 'Ipoh', 4.5975, 101.0901, 'review'], ['Sample Family Clinic', 'clinic', 'MY-10', 'Shah Alam', 3.0733, 101.5185, 'discovered'],
    ['Sample Nasi Kandar', 'restaurant', 'MY-07', 'George Town', 5.4141, 100.3288, 'contacted'], ['Sample Coffee Bar', 'cafe', 'MY-14', 'Kuala Lumpur', 3.139, 101.6869, 'replied'],
    ['Sample Renovation Works', 'renovation', 'MY-01', 'Johor Bahru', 1.4927, 103.7414, 'discovered'], ['Sample Hair Studio', 'beauty', 'MY-04', 'Melaka', 2.1896, 102.2501, 'qualified'],
    ['Sample Tuition Centre', 'education', 'MY-05', 'Seremban', 2.7258, 101.9424, 'interested'], ['Sample Homestay', 'hotel', 'MY-06', 'Kuantan', 3.8077, 103.326, 'discovered'],
    ['Sample Car Workshop', 'automotive', 'MY-13', 'Kuching', 1.5533, 110.3592, 'proposal'], ['Sample Florist', 'gifts', 'MY-12', 'Kota Kinabalu', 5.9804, 116.0735, 'discovered']
  ] as const;
  let made = 0;
  for (const [name, industry, state, city, lat, lng, stage] of rows) {
    await withOrg(scope, async (sql) => {
      if ((await sql`select 1 from businesses where is_sample and name = ${name}`).length) return;
      const r = await createBusiness(sql, scope, { name, industry, state, city, lat, lng, email: `${name.toLowerCase().replace(/\W+/g, '-')}@example.com`, is_sample: true, tags: ['sample'] }, { provider: 'sample', attribution: 'Invented sample data' });
      if (stage !== 'discovered') await setStage(sql, scope, r.id, stage);
      made++;
    });
  }
  console.log(`Added ${made} sample leads to ${org.name}. Remove them with: npm run seed:sample -- --remove`);
}
await closeDb();
