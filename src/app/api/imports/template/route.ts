import { toCsv } from '@/lib/csv';
import { TEMPLATE_HEADER } from '@/lib/import';
import { route } from '@/server/api';

/** Header only. An example row would end up in somebody's lead list. */
export const GET = route({ permission: 'data.read' }, async () =>
  new Response(toCsv(TEMPLATE_HEADER, []), { headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': 'attachment; filename="kode-scout-import-template.csv"' } })
);
