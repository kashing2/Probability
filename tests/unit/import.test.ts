import { describe, expect, it } from 'vitest';
import { csvCell, toCsv, uncell } from '@/lib/csv';
import { findHeaderRow, parseIndustry, parseRow, parseState, similarity, suggestMapping } from '@/lib/import';

describe('column mapping', () => {
  it('recognises English, Malay and Chinese headers', () => {
    expect(suggestMapping(['Company Name', 'Tel No.', 'E-mail', 'Website URL', 'State'])).toEqual({ name: 0, phone: 1, email: 2, website_url: 3, state: 4 });
    expect(suggestMapping(['Nama Kedai', 'No. Telefon', 'Emel', 'Laman Web', 'Negeri', 'Poskod', 'Catatan'])).toEqual({ name: 0, phone: 1, email: 2, website_url: 3, state: 4, postcode: 5, notes: 6 });
    expect(suggestMapping(['公司名称', '联系电话', '电子邮箱', '网址', '地址', '州', '行业'])).toEqual({ name: 0, phone: 1, email: 2, website_url: 3, address: 4, state: 5, industry: 6 });
  });
  it('does not take a person’s name for the business or a phone column', () => {
    expect(suggestMapping(['Contact Person', 'Shop Name', 'Office Phone (main)'])).toEqual({ name: 1, phone: 2 });
  });
  it('skips a title line above the header', () => {
    expect(findHeaderRow([['Klinik list 2026', '', ''], ['', '', ''], ['Name', 'Phone', 'City'], ['A', '1', 'B']])).toBe(2);
  });
  it('understands state and industry names', () => {
    expect(['Pulau Pinang', 'N. Sembilan', 'W.P. Kuala Lumpur', 'K. Lumpur', '霹雳州', 'MY-01', 'Texas'].map(parseState)).toEqual(['MY-07', 'MY-05', 'MY-14', 'MY-14', 'MY-08', 'MY-01', null]);
    expect(['Klinik Gigi', 'dental_clinic', '牙科', 'Restaurants', 'Quantum things'].map(parseIndustry)).toEqual(['dental', 'dental', 'dental', 'restaurant', null]);
  });
});

describe('row validation drops what it cannot trust', () => {
  const m = { name: 0, phone: 1, email: 2, website_url: 3, postcode: 4 };
  const fields = (cells: string[]) => parseRow(cells, m, 2);
  it('reports and leaves out invalid contacts', () => {
    const r = fields(['Kedai A', 'call me', 'ali at mail', 'no site yet', '5000']);
    expect(r.input).toEqual({ name: 'Kedai A' });
    expect(r.warnings.map((w) => w.field)).toEqual(['postcode', 'phone', 'email', 'website_url']);
    expect(r.error).toBeNull();
  });
  it('refuses a phone number that Excel cut to scientific notation', () => {
    const r = fields(['Kedai A', '6.0123E+10', '', '', '']);
    expect(r.input.phone).toBeUndefined();
    expect(r.warnings[0]!.message).toContain('scientific');
  });
  it('keeps the first of several numbers and says so', () => {
    const r = fields(['Kedai A', '05-254 1111 / 012-345 6789', '', '', '']);
    expect(r.input.phone).toBe('+6052541111');
    expect(r.warnings[0]!.message).toContain('More than one number');
  });
  it('needs a name and treats placeholders as empty', () => {
    expect(fields(['-', '05-2541111', '', '', '']).error).toBe('No business name.');
    expect(fields(['Kedai A', 'N/A', 'tiada', '-', '30000'])).toMatchObject({ input: { name: 'Kedai A', postcode: '30000' }, warnings: [] });
  });
});

describe('CSV output', () => {
  it.each(['=HYPERLINK("http://x","y")', '+60123456789', '-1+1', '@SUM(A1)', '\t=1', ' =1', '＝1+1'])('never starts a cell with a formula: %s', (v) => {
    expect(csvCell(v).replace(/^"/, '')).toMatch(/^'/);
    expect(uncell(csvCell(v).replace(/^"|"$/g, '').replace(/""/g, '"'))).toBe(v);
  });
  it('quotes separators and leaves numbers and ordinary text alone', () => {
    expect(toCsv(['a', 'b'], [['Tan, Lee & Co', 4.5], ['say "hi"', null], [`D'Rasa`, -2.5]])).toBe('\uFEFFa,b\r\n"Tan, Lee & Co",4.5\r\n"say ""hi""",\r\nD\'Rasa,-2.5\r\n');
  });
});

it('measures similarity the way pg_trgm does', () => {
  expect(similarity('klinik gigi sinar', 'klinik gigi sinar')).toBe(1);
  expect(similarity('word', 'two words')).toBeCloseTo(0.363636, 4); // value from the pg_trgm documentation
});
