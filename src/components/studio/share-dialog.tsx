'use client';
import { Copy } from 'lucide-react';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { ago, date } from '@/lib/format';
import { Badge, Button, Dialog, ErrorNote, Field, Input, Select, Skeleton, useToast } from '../ui';
import { Note, type Detail } from './shared';

interface LinkRow { id: string; label: string | null; expires_at: string; views: number; last_viewed_at: string | null; created_at: string; created_by: string | null; status: 'active' | 'expired' | 'revoked' }
const DAYS = [3, 7, 14, 30, 60, 90];

export function ShareDialog({ open, onClose, data, before }: { open: boolean; onClose: () => void; data: Detail; before: () => Promise<void> }) {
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
    } catch (e) { toast(errorText(e), { tone: 'error' }); } finally { setBusy(false); }
  };
  const revoke = async (l: LinkRow) => {
    try { await api(`${path}/${l.id}`, { method: 'DELETE' }); toast('Link turned off. It no longer opens.'); void mutate(); } catch (e) { toast(errorText(e), { tone: 'error' }); }
  };
  const copy = async () => {
    try { await navigator.clipboard.writeText(made!.url); toast('Link copied.'); } catch { toast('Copying is blocked here. Select the address and copy it yourself.', { tone: 'error' }); }
  };
  return (
    <Dialog open={open} onClose={close} title="Share this concept">
      {data.business.do_not_contact ? <Note tone="warn">This business asked not to be contacted, so its concept cannot be shared.</Note> : made ? (
        <div className="flex flex-col gap-3">
          <Field label="Private link" hint="Copy it now. For safety it is not stored and cannot be shown again.">
            {(id) => <div className="flex gap-2"><Input id={id} readOnly value={made.url} onFocus={(e) => e.target.select()} /><Button variant="primary" onClick={copy}><Copy className="size-3.5" />Copy</Button></div>}
          </Field>
          <p className="text-sm text-fg-3">Works until {date(made.expires_at)}. Nothing has been sent to the business.</p>
          <div><Button size="sm" onClick={() => setMade(null)}>Create another link</Button></div>
        </div>
      ) : (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-fg-3">Anyone with the link can see the concept without signing in. It always shows the latest version, says that it is an unofficial proposal, and stays out of search engines.</p>
          <div className="grid gap-3 sm:grid-cols-[1fr_9rem]">
            <Field label="Note for your team, optional">{(id) => <Input id={id} value={label} maxLength={80} onChange={(e) => setLabel(e.target.value)} placeholder="For example: meeting with the owner" />}</Field>
            <Field label="Works for">{(id) => <Select id={id} value={days} onChange={(e) => setDays(Number(e.target.value))}>{DAYS.map((d) => <option key={d} value={d}>{d} days</option>)}</Select>}</Field>
          </div>
          <div><Button variant="primary" busy={busy} onClick={create}>Create link</Button></div>
        </div>
      )}
      <h3 className="mb-2 mt-6 text-sm">Links</h3>
      {error ? <ErrorNote onRetry={() => mutate()}>{error.message}</ErrorNote> : !links ? <Skeleton className="h-12" /> : !links.items.length ? <p className="text-sm text-fg-3">No links yet.</p> : (
        <ul className="divide-y divide-line rounded-md border border-line">
          {links.items.map((l) => (
            <li key={l.id} className="flex items-center justify-between gap-3 px-3 py-2.5">
              <div className="min-w-0">
                <p className="truncate text-sm">{l.label ?? `Created ${date(l.created_at)}`}{l.created_by && <span className="text-fg-3"> by {l.created_by}</span>}</p>
                <p className="text-xs text-fg-3">{l.views ? `${l.views} ${l.views === 1 ? 'view' : 'views'}, last ${ago(l.last_viewed_at)}` : 'Not opened yet'}{l.status === 'active' && `. Works until ${date(l.expires_at)}`}</p>
              </div>
              {l.status === 'active' ? <Button size="sm" onClick={() => revoke(l)}>Turn off</Button> : <Badge>{l.status === 'expired' ? 'Expired' : 'Turned off'}</Badge>}
            </li>
          ))}
        </ul>
      )}
    </Dialog>
  );
}
