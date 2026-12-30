import { describe, expect, it } from 'vitest';
import { placeCandidates, parseQuery } from '@/lib/query';
import { INDUSTRIES, TRADES } from '@/lib/taxonomy';

const parsed = (t: string) => { const p = parseQuery(t); return { i: p.industries, t: p.trades, presence: p.presence, places: placeCandidates(p.rest).map((x) => x.toLowerCase()) }; };

describe('search sentences', () => {
  it('reads the same request in English, Bahasa Melayu and Chinese', () => {
    for (const [q, place] of [['dental clinics in Ipoh without a website', 'ipoh'], ['klinik gigi di Ipoh tanpa laman web', 'ipoh'], ['怡保没有网站的牙科诊所', '怡保']] as const) {
      const r = parsed(q);
      expect(r.i, q).toContain('dental');
      expect(r.presence, q).toBe('none_listed');
      expect(r.places, q).toContain(place);
    }
  });
  it('narrows a wide industry to the trade that was named', () => {
    expect(parsed('florists in Penang').t).toEqual(['florist']);
    expect(parsed('aircon service Shah Alam').t).toEqual(['aircon']);
  });
  it('invents no criteria for words it does not know', () => {
    expect(parsed('zzyzx qwerty')).toMatchObject({ i: [], t: [], presence: 'any' });
  });
});

describe('taxonomy', () => {
  it('has clean, unique ids and points every trade at a real industry', () => {
    const ids = TRADES.map((t) => t.id);
    expect(ids.filter((x) => !/^[a-z]+$/.test(x))).toEqual([]);
    expect(new Set(ids).size).toBe(ids.length);
    expect(TRADES.filter((t) => !INDUSTRIES.some((i) => i.id === t.industry)).map((t) => t.id)).toEqual([]);
  });
});
