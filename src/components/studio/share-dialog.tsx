'use client';
import { Copy } from 'lucide-react';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { Badge, Button, Dialog, ErrorNote, Field, Input, Select, Skeleton, useToast } from '../ui';
import { Note, type Detail } from './shared';
import { useTr } from '../i18n';

interface LinkRow { id: string; label: string | null; expires_at: string; views: number; last_viewed_at: string | null; created_at: string; created_by: string | null; status: 'active' | 'expired' | 'revoked' }
const DAYS = [3, 7, 14, 30, 60, 90];

export function ShareDialog({ open, onClose, data, before }: { open: boolean; onClose: () => void; data: Detail; before: () => Promise<void> }) {
  const tr = useTr();
  const path = `/api/concepts/${data.concept.id}/links`;
  const { data: links, error, mutate } = useApi<{ items: LinkRow[] }>(open ? path : null);
  const [days, setDays] = useState(14);
  const [label, setLabel] = useState('');
  const [made, setMade] = useState<{ url: string; expires_at: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const toast = useToast();
  const close = () => { setMade(null); setLabel(''); onClose(); };
  const create = async () => {
    setBusy(true);
    try {
      await before();
      setMade(await api(path, { body: { days, label: label.trim() || undefined } }));
      setLabel('');
      void mutate();
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); } finally { setBusy(false); }
  };
  const revoke = async (l: LinkRow) => {
    try { await api(`${path}/${l.id}`, { method: 'DELETE' }); toast(tr('Link turned off. It no longer opens.')); void mutate(); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  const copy = async () => {
    try { await navigator.clipboard.writeText(made!.url); toast(tr('Link copied.')); } catch { toast(tr('Copying is blocked here. Select the address and copy it yourself.'), { tone: 'error' }); }
  };
  return (
    <Dialog open={open} onClose={close} title={tr('Share this concept')}>
      {data.business.do_not_contact ? <Note tone="warn">{tr('This business asked not to be contacted, so its concept cannot be shared.')}</Note> : made ? (<div className="flex flex-col gap-3">
          <Field label={tr('Private link')} hint={tr('Copy it now. For safety it is not stored and cannot be shown again.')}>
            {(id) => <div className="flex gap-2"><Input id={id} readOnly value={made.url} onFocus={(e) => e.target.select()} /><Button variant="primary" onClick={copy}><Copy className="size-3.5" />{tr('Copy')}</Button></div>}
          </Field>
          <p className="text-sm text-fg-3">{tr('Works until {0}. Nothing has been sent to the business.', tr.date(made.expires_at))}</p>
          <div><Button size="sm" onClick={() => setMade(null)}>{tr('Create another link')}</Button></div>
        </div>) : (<div className="flex flex-col gap-3">
          <p className="text-sm text-fg-3">{tr('Anyone with the link can see the concept without signing in. It always shows the latest version, says that it is an unofficial proposal, and stays out of search engines.')}</p>
          <div className="grid gap-3 sm:grid-cols-[1fr_9rem]">
            <Field label={tr('Note for your team, optional')}>{(id) => <Input id={id} value={label} maxLength={80} onChange={(e) => setLabel(e.target.value)} placeholder={tr('For example: meeting with the owner')} />}</Field>
            <Field label={tr('Works for')}>{(id) => <Select id={id} value={days} onChange={(e) => setDays(Number(e.target.value))}>{DAYS.map((d) => <option key={d} value={d}>{tr('{0} days', tr(d))}</option>)}</Select>}</Field>
          </div>
          <div><Button variant="primary" busy={busy} onClick={create}>{tr('Create link')}</Button></div>
        </div>)}
      <h3 className="mb-2 mt-6 text-sm">{tr('Links')}</h3>
      {error ? <ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote> : !links ? <Skeleton className="h-12" /> : !links.items.length ? <p className="text-sm text-fg-3">{tr('No links yet.')}</p> : (<ul className="divide-y divide-line rounded-md border border-line">
          {links.items.map((l) => (
            <li key={l.id} className="flex items-center justify-between gap-3 px-3 py-2.5">
              <div className="min-w-0">
                <p className="truncate text-sm">{l.label || tr('Created {0}', tr.date(l.created_at))}{l.created_by && <span className="text-fg-3">{tr('by {0}', l.created_by)}</span>}</p>
                <p className="text-xs text-fg-3">{l.views ? tr('{0} {1}, last {2}', l.views, l.views === 1 ? 'view' : 'views', tr.ago(l.last_viewed_at)) : tr('Not opened yet')}{l.status === 'active' && tr('. Works until {0}', tr.date(l.expires_at))}</p>
              </div>
              {l.status === 'active' ? <Button size="sm" onClick={() => revoke(l)}>{tr('Turn off')}</Button> : <Badge>{l.status === 'expired' ? tr('Expired') : tr('Turned off')}</Badge>}
            </li>
          ))}
        </ul>)}
    </Dialog>
  );
}
