import { createHash } from 'node:crypto';
import Papa from 'papaparse';
import { readSheet } from 'read-excel-file/node';
import { findHeaderRow, IMPORT_FIELDS, metresBetween, parseRow, similarity, suggestMapping, type ImportField, type Mapping, type ParsedRow } from '@/lib/import';
import { domainOf, isHostedProfile, normalizeName, parsePhone } from '@/lib/normalize';
import { audit } from './audit';
import { compareRecords, createBusiness, orgSettings } from './businesses';
import { json, system, withOrg, type Scope, type Tx } from './db';
import { AppError, badRequest } from './errors';

export const MAX_BYTES = 5 * 1024 * 1024;
export const MAX_ROWS = 5000;
const MAX_COLUMNS = 100;
const MAX_UNZIPPED = 80 * 1024 * 1024;
/** Score at which createBusiness treats two records as the same business. */
const SAME = 0.8;

/* ---------- reading the file ---------- */

/** An xlsx file is a zip. Its directory states the unpacked size, so an oversized one is refused before unpacking. */
function unzippedSize(buf: Buffer): number {
  const end = buf.lastIndexOf(Buffer.from('PK\x05\x06', 'latin1'));
  if (end < 0 || end + 20 > buf.length) return Infinity;
  let at = buf.readUInt32LE(end + 16);
  let total = 0;
  for (let n = buf.readUInt16LE(end + 10); n > 0; n--) {
    if (at + 46 > buf.length || buf.readUInt32LE(at) !== 0x02014b50) return Infinity;
    total += buf.readUInt32LE(at + 24);
    at += 46 + buf.readUInt16LE(at + 28) + buf.readUInt16LE(at + 30) + buf.readUInt16LE(at + 32);
  }
  return total;
}

/** Excel saves CSV in the computer's own encoding: GB18030 on Chinese Windows, Windows-1252 on most others. */
export function decodeText(buf: Buffer): { text: string; encoding: string } {
  if (buf[0] === 0xff && buf[1] === 0xfe) return { text: new TextDecoder('utf-16le').decode(buf), encoding: 'UTF-16' };
  if (buf[0] === 0xfe && buf[1] === 0xff) return { text: new TextDecoder('utf-16be').decode(buf), encoding: 'UTF-16' };
  try {
    return { text: new TextDecoder('utf-8', { fatal: true }).decode(buf), encoding: 'UTF-8' };
  } catch {
    // Chinese text is made of byte pairs, so high bytes come in even runs. A lone one is an accented Latin letter.
    const odd = (buf.toString('latin1').match(/[\x80-\xff]+/g) ?? []).some((run) => run.length % 2);
    if (!odd)
      try {
        return { text: new TextDecoder('gb18030', { fatal: true }).decode(buf), encoding: 'GB18030 (Chinese)' };
      } catch {}
    return { text: new TextDecoder('windows-1252').decode(buf), encoding: 'Windows-1252' };
  }
}

export interface Sheet {
  filename: string;
  encoding: string;
  headers: string[];
  /** Zero-based position of the header, so that row numbers match what the person sees in the spreadsheet. */
  headerRow: number;
  rows: { row: number; cells: string[] }[];
  hash: string;
}

export async function readFileRows(filename: string, buf: Buffer): Promise<Sheet> {
  if (!buf.length) throw badRequest('The file is empty.');
  if (buf.length > MAX_BYTES) throw new AppError(413, 'The file is larger than 5 MB. Split it and import the parts.');
  let grid: string[][];
  let encoding: string;
  if (buf.subarray(0, 4).toString('latin1') === 'PK\x03\x04') {
    if (unzippedSize(buf) > MAX_UNZIPPED) throw new AppError(413, 'This spreadsheet is too large once unpacked. Save the sheet as CSV and try again.');
    const sheet = await readSheet(buf).catch(() => {
      throw badRequest('This file could not be read as an Excel workbook. Save it as .xlsx or .csv and try again.');
    });
    grid = sheet.map((r) => r.map((c) => (c === null || c === undefined ? '' : c instanceof Date ? c.toISOString().slice(0, 10) : String(c))));
    encoding = 'Excel';
  } else if (buf.subarray(0, 4).toString('hex') === 'd0cf11e0') {
    throw badRequest('This is the old Excel format (.xls). Save it as .xlsx or .csv and try again.');
  } else {
    const t = decodeText(buf);
    encoding = t.encoding;
    if (encoding !== 'UTF-16' && t.text.includes('\u0000')) throw badRequest('This is not a CSV or Excel file.');
    grid = Papa.parse<string[]>(t.text.replace(/^\uFEFF/, ''), { skipEmptyLines: false }).data;
  }
  const headerRow = findHeaderRow(grid);
  if (headerRow < 0) throw badRequest('The file has no rows.');
  const width = Math.min(MAX_COLUMNS, Math.max(...grid.slice(headerRow, headerRow + 50).map((r) => r.length)));
  const headers = Array.from({ length: width }, (_, i) => (grid[headerRow]![i] ?? '').trim() || `Column ${i + 1}`);
  const rows = grid
    .map((cells, i) => ({ row: i + 1, cells: cells.slice(0, width) }))
    .slice(headerRow + 1)
    .filter((r) => r.cells.some((c) => c.trim()));
  if (!rows.length) throw badRequest('The file has a header but no rows below it.');
  if (rows.length > MAX_ROWS) throw new AppError(413, `The file has ${rows.length.toLocaleString('en')} rows. Import up to ${MAX_ROWS.toLocaleString('en')} at a time.`);
  return { filename: filename.replace(/^.*[\\/]/, '').slice(0, 200) || 'import', encoding, headers, headerRow, rows, hash: createHash('sha256').update(buf).digest('hex').slice(0, 20) };
}

const FIELD_IDS = new Set<string>(IMPORT_FIELDS.map((f) => f.id));
/** The mapping comes from the browser: keep known fields that point at existing columns. */
export function checkMapping(raw: unknown, width: number): Mapping {
  const out: Mapping = {};
  for (const [f, i] of Object.entries((raw ?? {}) as Record<string, unknown>))
    if (FIELD_IDS.has(f) && Number.isInteger(i) && (i as number) >= 0 && (i as number) < width) out[f as ImportField] = i as number;
  return out;
}

/* ---------- preview ---------- */

export interface RowDuplicate {
  /** Another line of the same file, or an existing lead. */
  row?: number;
  id?: string;
  name: string;
  /** True when the import will join the two instead of adding a new lead. */
  same: boolean;
  reasons: string[];
}
export interface PreviewRow extends ParsedRow {
  duplicate: RowDuplicate | null;
}
export interface Preview {
  filename: string;
  encoding: string;
  headers: string[];
  mapping: Mapping;
  /** First values of each column, to help with mapping. */
  samples: string[][];
  total: number;
  counts: { ready: number; no_name: number; warnings: number; in_file: number; existing: number; possible: number };
  /** Every row that needs attention (up to 300), then ordinary rows up to 100. */
  rows: PreviewRow[];
}

function keysOf(r: ParsedRow) {
  const url = r.input.website_url && !isHostedProfile(r.input.website_url) ? r.input.website_url : null;
  return { name_norm: normalizeName(r.input.name), website_domain: domainOf(url), phone_norm: parsePhone(r.input.phone)?.e164 ?? null, email: r.input.email ?? null, postcode: r.input.postcode ?? null };
}

export async function previewImport(scope: Scope, sheet: Sheet, chosen?: Mapping): Promise<Preview> {
  const mapping = chosen ?? suggestMapping(sheet.headers);
  const parsed = sheet.rows.map((r) => parseRow(r.cells, mapping, r.row));
  const usable = parsed.map((p, i) => ({ p, i, k: keysOf(p) })).filter((x) => !x.p.error);
  const dup = new Map<number, RowDuplicate>();

  // Rows of a file that was imported before keep their id and always reach the same lead.
  const again = await withOrg(scope, (sql) => sql`select s.external_id, b.id, b.name from business_sources s join businesses b on b.id = s.business_id where s.provider = 'csv' and s.external_id = any(${usable.map((x) => `${sheet.hash}:${x.p.row}`)})`);
  const rowIndex = new Map(usable.map((x) => [`${sheet.hash}:${x.p.row}`, x.i]));
  const best = new Map<number, number>();
  for (const r of again) {
    const i = rowIndex.get(r.external_id)!;
    best.set(i, 1);
    dup.set(i, { id: r.id, name: r.name, same: true, reasons: ['imported from this file before'] });
  }

  // Against existing leads: shared domain, phone, email or identical name. Similar names are compared one by one while importing.
  const hits = await withOrg(
    scope,
    (sql) => sql`
    with r as (select * from unnest(${usable.map((x) => x.i)}::int[], ${usable.map((x) => x.k.name_norm)}::text[], ${usable.map((x) => x.k.website_domain)}::text[], ${usable.map((x) => x.k.phone_norm)}::text[], ${usable.map((x) => x.k.email)}::text[]) as r(i, n, d, p, e)),
      pairs as (select r.i, r.n, b.id from r join businesses b on b.website_domain = r.d where b.merged_into is null
        union select r.i, r.n, b.id from r join businesses b on b.phone_norm = r.p where b.merged_into is null
        union select r.i, r.n, b.id from r join businesses b on b.email = r.e where b.merged_into is null
        union select r.i, r.n, b.id from r join businesses b on b.name_norm = r.n where b.merged_into is null)
    select p.i, b.id, b.name, b.website_domain, b.phone_norm, b.email, b.postcode, st_y(b.geom) as lat, st_x(b.geom) as lng, similarity(b.name_norm, p.n) as sim
    from pairs p join businesses b on b.id = p.id limit 50000`
  );
  const byIndex = new Map(usable.map((x) => [x.i, x]));
  for (const h of hits) {
    const x = byIndex.get(h.i)!;
    const c = compareRecords(x.k, h as never, h.sim, metresBetween(x.p.input, { lat: h.lat ?? undefined, lng: h.lng ?? undefined }));
    if ((c.score < 0.55 && !c.branch) || (best.get(h.i) ?? 0) >= c.score) continue;
    best.set(h.i, c.score);
    dup.set(h.i, { id: h.id, name: h.name, same: c.score >= SAME && !c.branch, reasons: c.reasons });
  }

  // Against earlier lines of the same file, through the same keys.
  const seen = new Map<string, typeof usable>();
  for (const x of usable) {
    const keys = [`n:${x.k.name_norm}`, x.k.website_domain && `d:${x.k.website_domain}`, x.k.phone_norm && `p:${x.k.phone_norm}`, x.k.email && `e:${x.k.email}`].filter((k): k is string => !!k);
    if (!dup.get(x.i)?.same) {
      const near = [...new Set(keys.flatMap((k) => (seen.get(k) ?? []).slice(0, 20)))].map((o) => ({ o, c: compareRecords(x.k, o.k, similarity(x.k.name_norm, o.k.name_norm), metresBetween(x.p.input, o.p.input)) }));
      const top = near.filter((n) => n.c.score >= 0.55).sort((a, b) => b.c.score - a.c.score)[0];
      if (top && top.c.score > (best.get(x.i) ?? 0)) dup.set(x.i, { row: top.o.p.row, name: top.o.p.input.name, same: top.c.score >= SAME && !top.c.branch, reasons: top.c.reasons });
    }
    for (const k of keys) seen.set(k, [...(seen.get(k) ?? []), x]);
  }

  const all: PreviewRow[] = parsed.map((p, i) => ({ ...p, duplicate: dup.get(i) ?? null }));
  const attention = all.filter((r) => r.error || r.warnings.length || r.duplicate).slice(0, 300);
  const plain = all.filter((r) => !r.error && !r.warnings.length && !r.duplicate).slice(0, 100);
  const dups = [...dup.values()];
  return {
    filename: sheet.filename, encoding: sheet.encoding, headers: sheet.headers, mapping, total: all.length,
    samples: sheet.headers.map((_, c) => sheet.rows.map((r) => (r.cells[c] ?? '').trim()).filter(Boolean).slice(0, 3).map((v) => v.slice(0, 80))),
    counts: {
      ready: usable.length, no_name: all.length - usable.length, warnings: all.filter((r) => r.warnings.length).length,
      in_file: dups.filter((d) => d.row && d.same).length, existing: dups.filter((d) => d.id && d.same).length, possible: dups.filter((d) => !d.same).length
    },
    rows: [...attention, ...plain]
  };
}

/* ---------- commit ---------- */

export interface ImportResult {
  id: string;
  total: number;
  created: number;
  matched: number;
  skipped: number;
  /** Created leads whose contact details were already on the do-not-contact list. */
  suppressed: number;
  /** Uncertain duplicates listed for a person to decide. */
  to_review: number;
  warnings: number;
  errors: { row: number; name: string; message: string }[];
}

/**
 * Imports in short transactions, one savepoint per row, so a bad row is reported and the rest continue. Rows carry an
 * id made from the file's content, so importing the same file twice updates the same leads instead of adding them again.
 */
export async function runImport(scope: Scope, sheet: Sheet, mapping: Mapping, o: { tags?: string[]; assignTo?: string | null } = {}, onProgress?: (done: number, total: number) => void): Promise<ImportResult> {
  if (mapping.name === undefined) throw badRequest('Choose the column that holds the business name.');
  const total = sheet.rows.length;
  const named = Object.fromEntries(Object.entries(mapping).map(([f, i]) => [f, sheet.headers[i!]]));
  const { id, settings } = await withOrg(scope, async (sql) => {
    if (o.assignTo && !(await sql`select 1 from memberships where user_id = ${o.assignTo}`).length) throw badRequest('That person is not in your team.');
    const [r] = await sql`insert into imports (org_id, filename, total, created, updated, skipped, mapping, created_by) values (${scope.orgId}, ${sheet.filename}, ${total}, 0, 0, 0, ${sql.json(json(named))}, ${scope.userId}) returning id`;
    return { id: r!.id as string, settings: await orgSettings(sql, scope) };
  });
  const res: ImportResult = { id, total, created: 0, matched: 0, skipped: 0, suppressed: 0, to_review: 0, warnings: 0, errors: [] };
  const BATCH = 50;
  let analyzed = 100;
  for (let at = 0; at < total; at += BATCH) {
    await withOrg(scope, async (sql) => {
      for (const r of sheet.rows.slice(at, at + BATCH)) {
        const p = parseRow(r.cells, mapping, r.row);
        if (p.error) {
          res.skipped++;
          res.errors.push({ row: p.row, name: p.input.name, message: p.error });
          continue;
        }
        if (p.warnings.length) res.warnings++;
        try {
          const made = await sql.savepoint(async (tx) => {
            const sp = tx as unknown as Tx;
            const c = await createBusiness(sp, scope, { ...p.input, tags: [...(p.input.tags ?? []), ...(o.tags ?? [])] },
              { provider: 'csv', external_id: `${sheet.hash}:${p.row}`, attribution: sheet.filename, fields: { ...p.input, row: p.row } }, { settings, assignTo: o.assignTo });
            if (p.notes) await sp`insert into activities (org_id, business_id, type, body, user_id, meta) select ${scope.orgId}, ${c.id}, 'note', ${p.notes}, ${scope.userId}, ${sp.json({ import: id })}
              where not exists (select 1 from activities where business_id = ${c.id} and type = 'note' and body = ${p.notes})`;
            const dnc = c.status === 'created' && (await sp`select 1 from businesses where id = ${c.id} and do_not_contact`).length > 0;
            return { ...c, dnc };
          });
          if (made.status === 'created') res.created++;
          else res.matched++;
          if (made.dnc) res.suppressed++;
          if (made.duplicates.some((d) => !d.branch)) res.to_review++;
        } catch (e) {
          res.skipped++;
          if (!(e instanceof AppError)) console.error('[import]', e);
          res.errors.push({ row: p.row, name: p.input.name, message: e instanceof AppError ? e.message : 'This row could not be saved.' });
        }
      }
      await sql`update imports set created = ${res.created}, updated = ${res.matched}, skipped = ${res.skipped}, errors = ${sql.json(json(res.errors.slice(0, 200)))} where id = ${id}`;
    });
    // Until PostgreSQL's own statistics catch up it plans for a small table and reads every lead for every row.
    if (at + BATCH >= analyzed * 2) {
      analyzed = at + BATCH;
      await system`analyze businesses, business_sources`;
    }
    onProgress?.(Math.min(at + BATCH, total), total);
  }
  await withOrg(scope, (sql) => audit(sql, scope, 'leads.imported', 'import', id, { filename: sheet.filename, total, created: res.created, matched: res.matched, skipped: res.skipped }));
  return { ...res, errors: res.errors.slice(0, 200) };
}

export const importHistory = (scope: Scope) =>
  withOrg(scope, async (sql) => ({
    items: await sql`select i.id, i.filename, i.total, i.created, i.updated as matched, i.skipped, i.errors, i.created_at, u.name as user_name from imports i left join users u on u.id = i.created_by order by i.created_at desc limit 30`
  }));
