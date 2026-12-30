import { parquetMetadataAsync, parquetReadObjects, type AsyncBuffer, type FileMetaData } from 'hyparquet';
import { compressors } from 'hyparquet-compressors';

/**
 * Minimal reader for Overture Maps GeoParquet on public S3. It reads each file's footer, keeps only the row
 * groups whose bounding box touches the requested area, and downloads just those columns with HTTP range requests.
 * https://docs.overturemaps.org  Places: CDLA-Permissive-2.0 / Apache-2.0 / CC0. Divisions and roads: ODbL (OpenStreetMap).
 */
const BASE = 'https://overturemaps-us-west-2.s3.amazonaws.com/';
export const OVERTURE_ATTRIBUTION = 'Overture Maps Foundation';

export type Bbox = [west: number, south: number, east: number, north: number];

async function request(url: string, init?: RequestInit, tries = 4): Promise<Response> {
  for (let n = 1; ; n++) {
    try {
      const r = await fetch(url, { ...init, signal: AbortSignal.timeout(60_000) });
      if (r.ok) return r;
      if (r.status < 500 && r.status !== 429) throw Object.assign(new Error(`Overture responded ${r.status}`), { fatal: true });
      throw new Error(`Overture responded ${r.status}`);
    } catch (e) {
      if (n >= tries || (e as { fatal?: boolean }).fatal) throw e;
      await new Promise((r) => setTimeout(r, 500 * 2 ** n));
    }
  }
}

export async function latestRelease(): Promise<string> {
  const xml = await (await request(`${BASE}?list-type=2&prefix=release/&delimiter=/`)).text();
  const all = [...xml.matchAll(/<Prefix>release\/([^<]+)\/<\/Prefix>/g)].map((m) => m[1]!).sort();
  const last = all.at(-1);
  if (!last) throw new Error('No Overture release found.');
  return last;
}

async function listFiles(release: string, theme: string, type: string) {
  const xml = await (await request(`${BASE}?list-type=2&prefix=release/${release}/theme=${theme}/type=${type}/`)).text();
  return [...xml.matchAll(/<Key>([^<]+)<\/Key>.*?<Size>(\d+)<\/Size>/gs)].map((m) => ({ key: m[1]!, size: Number(m[2]) }));
}

function remoteBuffer(key: string, size: number): AsyncBuffer {
  return {
    byteLength: size,
    async slice(start, end = size) {
      const r = await request(BASE + key, { headers: { range: `bytes=${start}-${end - 1}` } });
      return r.arrayBuffer();
    }
  };
}

async function pool<T>(items: T[], size: number, fn: (t: T) => Promise<void>) {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: Math.min(size, items.length) }, async () => {
      for (let t = queue.shift(); t !== undefined; t = queue.shift()) await fn(t);
    })
  );
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any -- untyped parquet columns, read defensively by callers
export type ParquetRow = Record<string, any>;

export interface ScanOptions {
  release: string;
  theme: 'places' | 'divisions' | 'transportation';
  type: string;
  bbox: Bbox;
  columns: string[];
  concurrency?: number;
  onRows: (rows: ParquetRow[]) => Promise<void> | void;
  onProgress?: (done: number, total: number) => void;
}

/** Streams the rows of every row group that may contain features inside `bbox`. Callers still filter exactly. */
export async function scan(o: ScanOptions) {
  const files = await listFiles(o.release, o.theme, o.type);
  if (!files.length) throw new Error(`Overture release ${o.release} has no ${o.theme}/${o.type}.`);
  const [w, s, e, n] = o.bbox;
  const parts: { file: AsyncBuffer; metadata: FileMetaData; rowStart: number; rowEnd: number }[] = [];
  await pool(files, 6, async ({ key, size }) => {
    const file = remoteBuffer(key, size);
    const metadata = await parquetMetadataAsync(file, { initialFetchSize: 4_000_000 });
    let start = 0;
    for (const g of metadata.row_groups) {
      const rows = Number(g.num_rows);
      const stat = (c: string) => g.columns.find((x) => x.meta_data?.path_in_schema.join('.') === `bbox.${c}`)?.meta_data?.statistics;
      const xmin = stat('xmin')?.min_value, xmax = stat('xmax')?.max_value, ymin = stat('ymin')?.min_value, ymax = stat('ymax')?.max_value;
      const outside =
        typeof xmin === 'number' && typeof xmax === 'number' && typeof ymin === 'number' && typeof ymax === 'number' &&
        (xmin > e || xmax < w || ymin > n || ymax < s);
      if (!outside) parts.push({ file, metadata, rowStart: start, rowEnd: start + rows });
      start += rows;
    }
  });
  let done = 0;
  await pool(parts, o.concurrency ?? 6, async (p) => {
    const rows = (await parquetReadObjects({ ...p, columns: o.columns, compressors })) as ParquetRow[];
    await o.onRows(rows);
    o.onProgress?.(++done, parts.length);
  });
}

export const bboxHits = (b: { xmin: number; xmax: number; ymin: number; ymax: number }, [w, s, e, n]: Bbox) =>
  b.xmin <= e && b.xmax >= w && b.ymin <= n && b.ymax >= s;
