'use client';
import { File as FileIcon, FileText, ImageIcon, Table2, Trash2, Upload } from 'lucide-react';
import { useRef, useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, cx, Dialog, ErrorNote, IconButton, Panel, Skeleton, useToast } from '../ui';
import { useTr } from '../i18n';

interface Attachment { id: string; name: string; mime: string; size: number; created_at: string; user_name: string | null }
const ACCEPT = '.pdf,.png,.jpg,.jpeg,.webp,.docx,.xlsx,.pptx,.csv,.txt';
const size = (n: number) => (n < 1024 * 1024 ? `${Math.max(1, Math.round(n / 1024))} KB` : `${(n / 1024 / 1024).toFixed(1)} MB`);
const icon = (m: string) => (m.startsWith('image/') ? ImageIcon : /sheet|csv/.test(m) ? Table2 : /pdf|word|text/.test(m) ? FileText : FileIcon);

export function AttachmentsPanel({ businessId }: { businessId: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const { data, error, mutate } = useApi<{ items: Attachment[] }>(`/api/businesses/${businessId}/files`);
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [over, setOver] = useState(false);
  const [removing, setRemoving] = useState<Attachment | null>(null);
  const toast = useToast();
  const write = can('leads.write');
  const upload = async (files: FileList | null) => {
    if (!files?.length) return;
    setBusy(true);
    for (const file of files) {
      if (file.size > 15 * 1024 * 1024) { toast(tr('{0} is larger than 15 MB.', file.name), { tone: 'error' }); continue; }
      const form = new FormData();
      form.append('file', file);
      await api(`/api/businesses/${businessId}/files`, { form }).catch((e) => toast(`${file.name}: ${tr(errorText(e))}`, { tone: 'error' }));
    }
    setBusy(false);
    if (input.current) input.current.value = '';
    void mutate();
  };
  const remove = async (f: Attachment) => {
    setRemoving(null);
    try { await api(`/api/attachments/${f.id}`, { method: 'DELETE' }); toast(tr('{0} deleted.', f.name)); void mutate(); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  return (
    <Panel title={tr('Files')} bodyClass="" action={write && <Button size="sm" busy={busy} onClick={() => input.current?.click()}><Upload className="size-3.5" />{tr('Upload')}</Button>}>
      <div onDragOver={(e) => { if (write) { e.preventDefault(); setOver(true); } }} onDragLeave={() => setOver(false)} onDrop={(e) => { e.preventDefault(); setOver(false); if (write) void upload(e.dataTransfer.files); }}
        className={cx('rounded-b-[7px] transition-colors', over && 'bg-violet-tint outline-1 -outline-offset-4 outline-dashed outline-violet-hi')}>
        <input ref={input} type="file" multiple accept={ACCEPT} className="hidden" onChange={(e) => void upload(e.target.files)} />
        {error && !data ? <div className="p-3"><ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote></div>
          : !data ? <div className="p-4"><Skeleton className="h-9" /></div>
            : !data.items.length ? <p className="px-4 py-5 text-sm text-fg-3">{write ? tr('Drop quotations, photos or briefs here. PDF, images, Office files, CSV or text, up to 15 MB each.') : tr('No files yet.')}</p>
              : (<ul className="divide-y divide-line">
                  {data.items.map((f) => {
                    const Icon = icon(f.mime);
                    return (
                      <li key={f.id} className="group flex items-center gap-3 px-4 py-2">
                        <Icon className="size-4 shrink-0 text-fg-3" aria-hidden />
                        <a href={`/api/files/${f.id}`} target="_blank" rel="noopener" className="min-w-0 flex-1 truncate text-sm text-fg-2 hover:text-fg hover:underline">{f.name}</a>
                        <span className="tnum shrink-0 text-xs text-fg-3">{size(f.size)}<span className="max-sm:hidden">, {tr.ago(f.created_at)}</span></span>
                        {write && <IconButton label={tr('Delete {0}', f.name)} onClick={() => setRemoving(f)} className="-mr-2 size-7 opacity-0 focus-visible:opacity-100 group-hover:opacity-100 max-md:opacity-60 [&_svg]:size-3.5"><Trash2 /></IconButton>}
                      </li>
                    );
                  })}
                </ul>)}
      </div>
      {removing && (<Dialog open size="sm" onClose={() => setRemoving(null)} title={tr('Delete this file?')} footer={<><Button onClick={() => setRemoving(null)}>{tr('Cancel')}</Button><Button variant="danger" onClick={() => remove(removing)}>{tr('Delete file')}</Button></>}>
          <p className="break-words text-sm text-fg-2">{tr('{0} is removed permanently for everyone in your team.', removing.name)}</p>
        </Dialog>)}
    </Panel>
  );
}
