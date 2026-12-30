import { route } from '@/server/api';
import { withOrg } from '@/server/db';
import { notFound } from '@/server/errors';
import { storage } from '@/server/storage';

/** Images and PDFs open in the browser. Everything else downloads, and nothing served here can run as a page. */
const INLINE = /^(image\/(jpeg|png|webp)|application\/pdf)$/;

export const GET = route({ permission: 'data.read', limit: 1200 }, async ({ scope, params, req }) => {
  const f = await withOrg(scope, async (sql) => (await sql`select name, mime, storage_key from files where id = ${params.id!}`)[0]);
  if (!f) throw notFound('File');
  const data = await storage.get(f.storage_key).catch(() => {
    throw notFound('File');
  });
  const inline = INLINE.test(f.mime) && !req.nextUrl.searchParams.has('download');
  return new Response(new Uint8Array(data), {
    headers: {
      'content-type': inline ? f.mime : 'application/octet-stream',
      'content-disposition': `${inline ? 'inline' : 'attachment'}; filename*=UTF-8''${encodeURIComponent(f.name)}`,
      'content-security-policy': "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; sandbox",
      'cache-control': 'private, max-age=86400, immutable'
    }
  });
});
