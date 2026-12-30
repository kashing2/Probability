import { randomUUID } from 'node:crypto';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import type { Scope, Tx } from './db';
import { env } from './env';

/** Object storage. The local driver is enough for one server; any other store only needs these three methods. */
export interface ObjectStore {
  put(key: string, data: Buffer, mime: string): Promise<void>;
  get(key: string): Promise<Buffer>;
  delete(key: string): Promise<void>;
}

class LocalStore implements ObjectStore {
  private resolve(key: string) {
    const root = path.resolve(env.storageDir);
    const file = path.resolve(root, key);
    if (!file.startsWith(root + path.sep)) throw new Error('Invalid storage key');
    return file;
  }
  async put(key: string, data: Buffer) {
    const f = this.resolve(key);
    await mkdir(path.dirname(f), { recursive: true });
    await writeFile(f, data);
  }
  get(key: string) {
    return readFile(this.resolve(key));
  }
  async delete(key: string) {
    await rm(this.resolve(key), { force: true });
  }
}

export const storage: ObjectStore = new LocalStore();

export interface NewFile {
  kind: 'screenshot' | 'attachment' | 'export' | 'portfolio';
  name: string;
  mime: string;
  data: Buffer;
  label?: string;
  width?: number;
  height?: number;
  businessId?: string;
  analysisId?: string;
  conceptId?: string;
  portfolioId?: string;
}

const EXT: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'application/pdf': 'pdf', 'text/html': 'html' };

/** Writes the object first, then its row, so a row never points at nothing. Served by /api/files/[id]. */
export async function saveFile(sql: Tx, scope: Scope, f: NewFile): Promise<string> {
  const key = `${scope.orgId}/${f.kind}/${randomUUID()}.${EXT[f.mime] ?? 'bin'}`;
  await storage.put(key, f.data, f.mime);
  const [row] = await sql`insert into files ${sql({
    org_id: scope.orgId,
    business_id: f.businessId ?? null,
    analysis_id: f.analysisId ?? null,
    concept_id: f.conceptId ?? null,
    portfolio_id: f.portfolioId ?? null,
    kind: f.kind,
    label: f.label ?? null,
    name: f.name.slice(0, 200),
    mime: f.mime,
    size: f.data.length,
    width: f.width ?? null,
    height: f.height ?? null,
    storage_key: key,
    created_by: scope.userId
  })} returning id`;
  return row!.id;
}
