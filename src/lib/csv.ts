/**
 * Spreadsheet programs run a cell as a formula when it starts with one of these characters, and business names in
 * public listings are written by strangers. A leading apostrophe makes the cell plain text.
 */
const FORMULA = /^\s*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]|^[\t\r\n]/;

export function csvCell(v: unknown): string {
  if (v === null || v === undefined) return '';
  if (typeof v === 'number') return Number.isFinite(v) ? String(v) : '';
  let s = v instanceof Date ? v.toISOString() : String(v);
  if (FORMULA.test(s)) s = `'${s}`;
  return /[",\r\n;\t]/.test(s) || s !== s.trim() ? `"${s.replace(/"/g, '""')}"` : s;
}
export const csvRow = (cells: unknown[]) => `${cells.map(csvCell).join(',')}\r\n`;
/** Excel only recognises UTF-8, and so Chinese names, when the file starts with a byte order mark. */
export const BOM = '\uFEFF';
export const toCsv = (header: string[], rows: unknown[][]) => BOM + csvRow(header) + rows.map(csvRow).join('');

/** Undoes the apostrophe above, so an exported file can be imported again unchanged. */
export const uncell = (s: string) => s.replace(/^'(?=\s*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]|[\t\r\n])/, '');
