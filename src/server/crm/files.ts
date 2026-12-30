import { audit } from '../audit';
import type { Scope, Tx } from '../db';
import { AppError, badRequest, notFound } from '../errors';
import { saveFile } from '../storage';

export const MAX_FILE = 15 * 1024 * 1024;
const OFFICE: [string, string][] = [
  ['word/', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
  ['xl/', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ['ppt/', 'application/vnd.openxmlformats-officedocument.presentationml.presentation']
];

/** Decides the type from the bytes. The name and the browser's claim are ignored, except to tell plain text from CSV. */
export function sniff(buf: Buffer, name = ''): string | null {
  const head = buf.subarray(0, 16).toString('latin1');
  if (head.startsWith('%PDF-')) return 'application/pdf';
  if (head.startsWith('\x89PNG\r\n\x1a\n')) return 'image/png';
  if (head.startsWith('\xff\xd8\xff')) return 'image/jpeg';
  if (head.startsWith('RIFF') && head.slice(8, 12) === 'WEBP') return 'image/webp';
  if (head.startsWith('PK\x03\x04')) {
    // Office files are zips that name their content types; other archives are refused.
    if (!buf.includes('[Content_Types].xml') || buf.includes('vbaProject.bin')) return null;
    return OFFICE.find(([dir]) => buf.includes(dir))?.[1] ?? null;
  }
  const ext = name.toLowerCase().match(/\.(csv|txt)$/)?.[1];
  if (!ext || buf.includes(0)) return null;
  try {
    new TextDecoder('utf-8', { fatal: true }).decode(buf);
    return ext === 'csv' ? 'text/csv' : 'text/plain';
  } catch {
    return null;
  }
}
export const IMAGE = /^image\/(png|jpeg|webp)$/;

/** Pixel size from the header, so the interface can reserve space. */
export function imageSize(buf: Buffer, mime: string): { width: number; height: number } | null {
  if (mime === 'image/png' && buf.length > 24) return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
  if (mime === 'image/jpeg')
    for (let i = 2; i + 9 < buf.length && buf[i] === 0xff; i += 2 + buf.readUInt16BE(i + 2)) {
      const m = buf[i + 1]!;
      if (m >= 0xc0 && m <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(m)) return { height: buf.readUInt16BE(i + 5), width: buf.readUInt16BE(i + 7) };
    }
  if (mime === 'image/webp' && buf.length > 30 && buf.toString('latin1', 12, 16) === 'VP8X') return { width: buf.readUIntLE(24, 3) + 1, height: buf.readUIntLE(27, 3) + 1 };
  return null;
}

/** Reads one uploaded file from a multipart request, within the size limit. */
export async function readUpload(req: Request, max = MAX_FILE): Promise<{ form: FormData; name: string; data: Buffer }> {
  const tooBig = () => new AppError(413, `The file is larger than ${Math.round(max / 1024 / 1024)} MB.`);
  // Refuse before buffering when the browser states the size. The real size is checked again below.
  if (Number(req.headers.get('content-length') ?? 0) > max + 256 * 1024) throw tooBig();
  const form = await req.formData().catch(() => {
    throw badRequest('Send the file as a form upload.');
  });
  const file = form.get('file');
  if (!(file instanceof File)) throw badRequest('Choose a file.');
  if (file.size > max) throw tooBig();
  if (!file.size) throw badRequest('The file is empty.');
  const name = file.name.replace(/^.*[\\/]/, '').replace(/[\x00-\x1f\x7f]/g, '').trim() || 'file';
  return { form, name, data: Buffer.from(await file.arrayBuffer()) };
}

/** A JSON value sent as a form field next to the file. */
export function formJson(form: FormData, key: string): unknown {
  const v = form.get(key);
  if (typeof v !== 'string' || !v) return undefined;
  try {
    return JSON.parse(v);
  } catch {
    throw badRequest(`${key} is not valid JSON.`);
  }
}

export const listFiles = async (sql: Tx, businessId: string) =>
  sql`select f.id, f.name, f.mime, f.size, f.created_at, f.created_by, u.name as user_name from files f left join users u on u.id = f.created_by where f.business_id = ${businessId} and f.kind = 'attachment' order by f.created_at desc`;

export async function attach(sql: Tx, scope: Scope, target: { businessId: string } | { portfolioId: string }, name: string, data: Buffer, label?: string): Promise<string> {
  const mime = sniff(data, name);
  const portfolio = 'portfolioId' in target;
  if (portfolio && !(mime && IMAGE.test(mime))) throw badRequest('Upload a PNG, JPEG or WebP image.');
  if (!mime) throw badRequest('This type of file is not accepted. Use PDF, PNG, JPEG, WebP, Word, Excel, PowerPoint, CSV or plain text.');
  // Checked first, so an unknown id does not leave a stored object behind.
  const found = portfolio ? await sql`select 1 from portfolio_projects where id = ${target.portfolioId}` : await sql`select 1 from businesses where id = ${target.businessId} and merged_into is null`;
  if (!found.length) throw notFound(portfolio ? 'Project' : 'Business');
  const id = await saveFile(sql, scope, { ...target, kind: portfolio ? 'portfolio' : 'attachment', name, mime, data, label, ...(imageSize(data, mime) ?? {}) });
  await audit(sql, scope, 'file.uploaded', portfolio ? 'portfolio' : 'business', portfolio ? target.portfolioId : target.businessId, { file: id, name, mime, size: data.length });
  return id;
}

/** Deletes the row and returns the storage key, which the caller removes after the transaction commits. */
export async function removeFile(sql: Tx, scope: Scope, id: string, allow: (kind: string) => boolean): Promise<string> {
  const [f] = await sql`select kind, name, storage_key, business_id, portfolio_id from files where id = ${id} and kind in ('attachment', 'portfolio')`;
  if (!f) throw notFound('File');
  if (!allow(f.kind)) throw new AppError(403, 'Your role does not allow this.');
  await sql`delete from files where id = ${id}`;
  await audit(sql, scope, 'file.deleted', f.kind === 'portfolio' ? 'portfolio' : 'business', f.portfolio_id ?? f.business_id, { name: f.name });
  return f.storage_key;
}
