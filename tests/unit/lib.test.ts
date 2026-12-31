import { describe, expect, it, vi } from 'vitest';
import { cronText, fromCron, toCron } from '@/lib/automation';
import { cleanEmail, cleanUrl, domainOf, isHostedProfile, normalizeName, parsePhone } from '@/lib/normalize';
import { can, ROLES } from '@/lib/permissions';
import { clientIp } from '@/server/api';
import { nextRun, scheduleBody } from '@/server/automation';
import { parseElement, buildQuery } from '@/server/discovery/osm';
import { google, parsePlace, textFor } from '@/server/discovery/google';

describe('normalising', () => {
  it('reads Malaysian phone numbers and rejects what is not one', () => {
    expect(parsePhone('012-345 6789')?.e164).toBe('+60123456789');
    expect(parsePhone('+60 5-545 0286')?.e164).toBe('+6055450286');
    expect(parsePhone('1234')).toBeNull();
  });
  it('compares names without legal suffixes and case', () => {
    expect(normalizeName('THE DENTISTS SDN. BHD.')).toBe(normalizeName('The Dentists'));
    expect(normalizeName('牙科诊所')).toBeTruthy();
  });
  it('accepts only web addresses', () => {
    expect(domainOf(cleanUrl('www.dentists.com.my/contact'))).toBe('dentists.com.my');
    // Two shops on one free host are two owners. Matching them would merge strangers.
    expect(domainOf('https://kedai-ali.blogspot.com/')).toBe('kedai-ali.blogspot.com');
    expect(domainOf('https://ali.wixsite.com/kedai')).not.toBe(domainOf('https://abu.wixsite.com/kedai'));
    expect(cleanUrl('javascript:alert(1)')).toBeNull();
    expect(cleanEmail('Hello@Shop.MY')).toBe('hello@shop.my');
    expect(isHostedProfile('https://www.facebook.com/shop')).toBe(true);
    expect(isHostedProfile('https://shop.my')).toBe(false);
  });
});
describe('schedules', () => {
  it('stores days and times as cron and reads them back', () => {
    for (const [t, d] of [['08:00', [0, 1, 2, 3, 4]], ['23:59', [6]], ['07:05', [0, 1, 2, 3, 4, 5, 6]]] as const) expect(fromCron(toCron(t, [...d]))).toEqual({ time: t, days: [...d] });
    expect(cronText('0 8 * * 1,2,3,4,5')).toBe('Weekdays at 08:00');
  });
  it('runs at the local time of the workspace', () => expect(nextRun('0 8 * * *', 'Asia/Kuala_Lumpur', new Date('2026-12-30T01:00:00Z')).toISOString()).toBe('2026-12-31T00:00:00.000Z'));
  it('refuses a schedule that would run more than hourly', () => {
    const b = { name: 'x', config: { criteria: {} } };
    expect(scheduleBody.safeParse({ ...b, cron: '*/5 * * * *' }).success).toBe(false);
    expect(scheduleBody.safeParse({ ...b, cron: 'nonsense' }).success).toBe(false);
    expect(scheduleBody.safeParse({ ...b, cron: '0 8 * * 1' }).success).toBe(true);
  });
});
describe('roles', () => {
  it('lets viewers read and nothing else', () => {
    expect(can('viewer', 'data.read')).toBe(true);
    for (const p of ['leads.write', 'leads.export', 'messages.approve', 'concepts.share', 'automation.write', 'settings.write', 'team.write', 'audit.read'] as const) expect(can('viewer', p), p).toBe(false);
    for (const r of ROLES) expect(can(r, 'team.write')).toBe(r === 'owner' || r === 'admin');
  });
});
describe('OpenStreetMap adapter', () => {
  const crit = { text: '', country: 'MY', industries: ['dental'], trades: [], place: null, presence: 'any' as const, need: null, keyword: '"];out;', contactable: false, includeChains: false };
  it('builds a query from our own patterns only', () => {
    const q = buildQuery(crit, [4.5, 101, 4.7, 101.2], 50);
    expect(q).toContain('(4.50000,101.00000,4.70000,101.20000)');
    expect(q).not.toContain('"];out;');
  });
  it('reads a way, keeps social pages apart from websites, and skips nameless elements', () => {
    expect(parseElement({ type: 'way', id: 7, center: { lat: 4.6, lon: 101.1 }, tags: { name: 'Klinik Pergigian A', amenity: 'dentist', website: 'https://facebook.com/klinika', phone: '05-111 2222; 05-333 4444' } })).toMatchObject({ id: 'way/7', industry: 'dental', lat: 4.6, website: null, socials: ['https://facebook.com/klinika'], phone: '05-111 2222' });
    expect(parseElement({ type: 'node', id: 1, tags: { amenity: 'dentist' } })).toBeNull();
  });
});
describe('Google Places adapter', () => {
  it('maps a place without inventing what is missing', () => {
    expect(parsePlace({ id: 'abc', displayName: { text: 'Shop' } })).toMatchObject({ name: 'Shop', phone: null, website: null, email: null, rating: null });
    expect(textFor({ text: '', country: 'MY', industries: ['dental'], trades: [], place: { id: 'x', name: 'Ipoh', subtype: 'locality', state: null }, presence: 'any', need: null, keyword: '', contactable: false, includeChains: false })).toMatch(/in Ipoh$/);
  });
  it('is marked as not storable and not exportable', () => expect(google.policy).toMatchObject({ storable: false, exportAllowed: false }));
});

describe('clientIp', () => {
  const ip = (v: string) => clientIp({ headers: new Headers({ 'x-forwarded-for': v }) });
  it('ignores addresses the visitor put in front, which would escape the sign-in limit', () => {
    expect(ip('203.0.113.9')).toBe('203.0.113.9');
    expect(ip('1.1.1.1, 2.2.2.2, 203.0.113.9')).toBe('203.0.113.9');
  });
  it('counts back over every proxy we run', () => {
    vi.stubEnv('TRUSTED_PROXIES', '2');
    expect(ip('1.1.1.1, 203.0.113.9, 10.0.0.1')).toBe('203.0.113.9');
    vi.unstubAllEnvs();
  });
});
