import { route } from '@/server/api';
import { formJson, readUpload } from '@/server/crm/files';
import { checkMapping, MAX_BYTES, previewImport, readFileRows } from '@/server/imports';

/** Reads the file and reports what an import would do. Nothing is stored. */
export const POST = route({ permission: 'leads.import', limit: 30 }, async ({ req, scope }) => {
  const { form, name, data } = await readUpload(req, MAX_BYTES);
  const sheet = await readFileRows(name, data);
  const chosen = formJson(form, 'mapping');
  return previewImport(scope, sheet, chosen ? checkMapping(chosen, sheet.headers.length) : undefined);
});
