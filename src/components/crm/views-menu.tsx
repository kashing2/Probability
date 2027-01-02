'use client';
import { Bookmark, X } from 'lucide-react';
import { useRef, useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, Input, useToast } from '../ui';
import type { Filters } from './filters';
import { Popover } from './popover';
import { useTr } from '../i18n';

interface View { id: string; name: string; criteria: Filters; created_by: string | null }
const same = (a: Filters, b: Filters) => JSON.stringify(Object.entries(a).filter(([, v]) => v).sort()) === JSON.stringify(Object.entries(b).filter(([, v]) => v).sort());

/** Named sets of filters and sorting, shared with the team. */
export function ViewsMenu({ filters, onOpen }: { filters: Filters; onOpen: (f: Filters) => void }) {
  const tr = useTr();
  const { can, userId } = useViewer();
  const { data, mutate } = useApi<{ items: View[] }>('/api/saved-views');
  const ref = useRef<HTMLSpanElement>(null);
  const [open, setOpen] = useState(false);
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const toast = useToast();
  const views = data?.items ?? [];
  const current = views.find((v) => same(v.criteria, filters));
  const save = async () => {
    setBusy(true);
    try {
      await api('/api/saved-views', { body: { name, criteria: filters } });
      toast(tr('View “{0}” saved for your team.', name.trim()));
      setName('');
      setOpen(false);
      void mutate();
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(false);
  };
  const remove = async (v: View) => {
    try { await api(`/api/saved-views?id=${v.id}`, { method: 'DELETE' }); void mutate(); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  return (
    <>
      <span ref={ref} className="inline-flex"><Button onClick={() => setOpen(!open)} aria-expanded={open}><Bookmark className="size-3.5" /><span className="max-w-32 truncate">{current?.name ?? tr('Views')}</span></Button></span>
      {open && (<Popover anchor={ref} onClose={() => setOpen(false)} label={tr('Saved views')} align="end" className="w-72">
          <div className="overflow-y-auto p-1">
            {views.map((v) => (
              <div key={v.id} className="group flex items-center rounded hover:bg-steel">
                <button type="button" onClick={() => { onOpen(v.criteria); setOpen(false); }} aria-current={v === current || undefined} className="min-h-8 min-w-0 flex-1 truncate px-2 text-left text-sm text-fg-2 hover:text-fg aria-[current]:text-fg max-md:min-h-10">{v.name}</button>
                {(v.created_by === userId || can('leads.delete')) && <button type="button" aria-label={tr('Delete view {0}', v.name)} onClick={() => remove(v)} className="mr-1 flex size-6 items-center justify-center rounded text-fg-3 opacity-0 hover:text-fg focus-visible:opacity-100 group-hover:opacity-100 max-md:opacity-100"><X className="size-3" /></button>}
              </div>
            ))}
            {!views.length && <p className="px-2 py-2.5 text-sm text-fg-3">{tr('No saved views yet. Set some filters, then save them here.')}</p>}
          </div>
          {can('leads.write') && Object.values(filters).some(Boolean) && !current && (<form className="flex gap-1.5 border-t border-line p-2" onSubmit={(e) => { e.preventDefault(); if (name.trim()) void save(); }}>
              <Input aria-label={tr('Name of the new view')} placeholder={tr('Name these filters')} value={name} maxLength={80} onChange={(e) => setName(e.target.value)} className="h-8" />
              <Button type="submit" busy={busy} disabled={!name.trim()} className="h-8">{tr('Save')}</Button>
            </form>)}
        </Popover>)}
    </>
  );
}
