import { z } from 'zod';
import { route } from '@/server/api';
import { formJson, readUpload } from '@/server/crm/files';
import { AppError } from '@/server/errors';
import { checkMapping, importHistory, MAX_BYTES, readFileRows, runImport } from '@/server/imports';

const options = z.object({ tags: z.array(z.string().trim().min(1).max(40)).max(10).default([]), assigned_to: z.uuid().nullish() }).default({ tags: [] });

export const GET = route({ permission: 'data.read' }, ({ scope }) => importHistory(scope));

/**
 * Answers with one JSON object per line: {"done","total"} while it works, then {"result"} or {"error"}.
 * A large file takes up to a minute. The import finishes even if the browser goes away.
 */
export const POST = route({ permission: 'leads.import', limit: 10 }, async ({ req, scope }) => {
  const { form, name, data } = await readUpload(req, MAX_BYTES);
  const opts = options.parse(formJson(form, 'options'));
  const sheet = await readFileRows(name, data);
  const mapping = checkMapping(formJson(form, 'mapping'), sheet.headers.length);
  if (mapping.name === undefined) throw new AppError(400, 'Choose the column that holds the business name.');
  const text = new TextEncoder();
  let open = true;
  return new Response(
    new ReadableStream({
      async start(c) {
        const send = (o: object) => void (open && c.enqueue(text.encode(`${JSON.stringify(o)}\n`)));
        try {
          send({ result: await runImport(scope, sheet, mapping, { tags: opts.tags, assignTo: opts.assigned_to }, (done, total) => send({ done, total })) });
        } catch (e) {
          if (!(e instanceof AppError)) console.error('[import]', e);
          send({ error: e instanceof AppError ? e.message : 'The import stopped because of a server error. Rows that were already saved are kept. Importing the file again is safe.' });
        }
        if (open) c.close();
      },
      cancel() {
        open = false;
      }
    }),
    { headers: { 'content-type': 'application/x-ndjson', 'cache-control': 'no-store', 'x-accel-buffering': 'no' } }
  );
});
