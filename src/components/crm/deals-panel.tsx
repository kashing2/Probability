'use client';
import { Plus } from 'lucide-react';
import { useState } from 'react';
import { SERVICE_IDS, SERVICE_LABEL } from '@/lib/catalogue';
import { api, errorText, useApi } from '@/lib/client';
import type { StageId } from '@/lib/stages';
import type { ServiceId } from '@/lib/taxonomy';
import type { Business, Deal } from '@/lib/types';
import { useViewer } from '../shell';
import { Badge, Button, Dialog, ErrorNote, Field, Input, MenuItem, Panel, Select, Skeleton, useToast } from '../ui';
import { useMembers, useRefresh } from './hooks';
import { RowMenu } from './popover';
import { LostDialog, useStageMove } from './stage-select';
import { useTr } from '../i18n';

const STATUS = { open: { label: 'Open', color: '#5b93ea' }, won: { label: 'Won', color: '#3fb27f' }, lost: { label: 'Lost', color: '#c65b5b' } } as const;

export function DealsPanel({ businessId }: { businessId: string }) {
  const tr = useTr();
  const { can } = useViewer();
  const { data, error, mutate } = useApi<{ items: Deal[] }>(`/api/businesses/${businessId}/deals`);
  const { data: detail } = useApi<{ business: Business }>(`/api/businesses/${businessId}`);
  const [editing, setEditing] = useState<Deal | 'new' | null>(null);
  const [offer, setOffer] = useState(false);
  const { move, dialog } = useStageMove((b) => { if (b) setOffer(false); });
  const open = data?.items.filter((d) => d.status === 'open') ?? [];
  const lead = detail?.business;
  return (
    <Panel title={tr('Deals')} bodyClass="" action={can('leads.write') && <Button size="sm" onClick={() => setEditing('new')}><Plus className="size-3.5" />{tr('Add deal')}</Button>}>
      {error && !data ? <div className="p-3"><ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote></div>
        : !data ? <div className="p-4"><Skeleton className="h-10" /></div>
          : !data.items.length ? <p className="px-4 py-5 text-sm text-fg-3">{tr('No deals yet. Add one when you have something to quote.')}</p>
            : (<ul className="divide-y divide-line">
                {data.items.map((d) => <DealRow key={d.id} deal={d} onEdit={() => setEditing(d)} onWon={(s) => setOffer(s === 'won')} />)}
                {open.length > 1 && <li className="flex justify-between px-4 py-2.5 text-xs text-fg-3"><span>{tr('{0} open deals', open.length)}</span><span className="tnum text-sm font-medium text-fg">{tr.money(open.reduce((s, d) => s + d.value, 0))}</span></li>}
              </ul>)}
      {offer && lead && lead.stage !== 'won' && (<div role="status" className="flex flex-wrap items-center gap-2 border-t border-line bg-slate px-4 py-2.5 text-sm text-fg-2">
          <span className="mr-auto">{tr('Move the lead to Won as well?')}</span>
          <Button size="sm" variant="ghost" onClick={() => setOffer(false)}>{tr('Not now')}</Button><Button size="sm" onClick={() => move(lead, 'won')}>{tr('Move')}</Button>
        </div>)}
      {editing && <DealDialog businessId={businessId} deal={editing === 'new' ? null : editing} suggested={lead?.recommended_services[0]} onClose={() => setEditing(null)} />}
      {dialog}
    </Panel>
  );
}

function DealRow({ deal: d, onEdit, onWon }: { deal: Deal; onEdit: () => void; onWon: (s: StageId | null) => void }) {
  const tr = useTr();
  const { can } = useViewer();
  const [open, setOpen] = useState<'lost' | 'delete' | null>(null);
  const toast = useToast();
  const refresh = useRefresh();
  const patch = async (body: object) => {
    const r = await api<{ suggested_stage: StageId | null }>(`/api/deals/${d.id}`, { method: 'PATCH', body });
    onWon(r.suggested_stage);
    void refresh(d.business_id);
  };
  const act = (run: () => Promise<unknown>) => { setOpen(null); run().catch((e) => toast(tr(errorText(e)), { tone: 'error' })); };
  const remove = () => act(async () => { await api(`/api/deals/${d.id}`, { method: 'DELETE' }); toast(tr('Deal deleted.')); void refresh(d.business_id); });
  return (
    <li className="flex items-center gap-3 px-4 py-2.5">
      <div className="min-w-0 flex-1">
        <p className="truncate text-sm">{d.title}</p>
        <p className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-fg-3">
          <Badge color={STATUS[d.status].color}>{tr(STATUS[d.status].label)}</Badge>
          {d.service && SERVICE_LABEL[d.service as ServiceId]?.en !== d.title && <span>{tr(SERVICE_LABEL[d.service as ServiceId]?.en) || d.service}</span>}
          {d.status === 'open' ? d.expected_close && <span>{tr('Expected {0}', tr.date(d.expected_close))}</span> : <span>{tr('Closed {0}', tr.date(d.closed_at))}</span>}
          {d.lost_reason && <span>{tr(d.lost_reason)}</span>}
        </p>
      </div>
      <span className="tnum text-sm font-medium">{tr.money(d.value)}</span>
      {can('leads.write') && (<RowMenu label={tr('Actions for {0}', d.title)} className="-mr-2">
          {(close) => (
            <>
              <MenuItem onClick={() => { close(); onEdit(); }}>{tr('Edit')}</MenuItem>
              {d.status === 'open' ? <><MenuItem onClick={() => { close(); act(() => patch({ status: 'won' })); }}>{tr('Mark as won')}</MenuItem><MenuItem onClick={() => { close(); setOpen('lost'); }}>{tr('Mark as lost')}</MenuItem></> : <MenuItem onClick={() => { close(); act(() => patch({ status: 'open' })); }}>{tr('Reopen')}</MenuItem>}
              <MenuItem danger onClick={() => { close(); setOpen('delete'); }}>{tr('Delete')}</MenuItem>
            </>
          )}
        </RowMenu>)}
      {open === 'lost' && <LostDialog title={tr('Mark {0} as lost', d.title)} note={tr('Only this deal is closed. The lead keeps its stage.')} onCancel={() => setOpen(null)} onConfirm={async (lost_reason) => { await patch({ status: 'lost', lost_reason }); setOpen(null); }} />}
      {open === 'delete' && (<Dialog open onClose={() => setOpen(null)} size="sm" title={tr('Delete this deal?')} footer={<><Button onClick={() => setOpen(null)}>{tr('Cancel')}</Button><Button variant="danger" onClick={remove}>{tr('Delete deal')}</Button></>}>
          <p className="text-sm text-fg-2">{tr('{0}, {1}. It disappears from revenue and analytics. If the business said no, mark it as lost instead.', d.title, tr.money(d.value))}</p>
        </Dialog>)}
    </li>
  );
}

function DealDialog({ businessId, deal, suggested, onClose }: { businessId: string; deal: Deal | null; suggested?: string; onClose: () => void }) {
  const tr = useTr();
  const { userId } = useViewer();
  const members = useMembers();
  const [f, setF] = useState({ title: deal?.title ?? '', service: deal ? (deal.service ?? '') : (suggested ?? ''), value: deal ? String(deal.value) : '', expected_close: deal?.expected_close ?? '', owner_id: deal ? (deal.owner_id ?? '') : userId });
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const refresh = useRefresh();
  const label = SERVICE_LABEL[f.service as ServiceId]?.en;
  const title = f.title.trim() || label || '';
  const save = async () => {
    set({ busy: true });
    try {
      const body = { title, service: f.service || null, value: Number(f.value), expected_close: f.expected_close || null, owner_id: f.owner_id || null };
      await (deal ? api(`/api/deals/${deal.id}`, { method: 'PATCH', body }) : api(`/api/businesses/${businessId}/deals`, { body }));
      void refresh(businessId);
      onClose();
    } catch (e) {
      set({ error: tr(errorText(e)) });
    }
  };
  return (
    <Dialog open onClose={onClose} title={deal ? tr('Edit deal') : tr('Add a deal')} footer={<><Button onClick={onClose}>{tr('Cancel')}</Button><Button variant="primary" busy={state.busy} disabled={!title || f.value === '' || !(Number(f.value) >= 0)} onClick={save}>{deal ? tr('Save') : tr('Add deal')}</Button></>}>
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label={tr('Service')}>{(id) => <Select id={id} value={f.service} onChange={(e) => setF({ ...f, service: e.target.value })}><option value="">{tr('Not set')}</option>{SERVICE_IDS.map((s) => <option key={s} value={s}>{tr(SERVICE_LABEL[s].en)}</option>)}</Select>}</Field>
        <Field label={tr('Value (RM)')}>{(id) => <Input id={id} type="number" min={0} step="any" inputMode="decimal" className="tnum" value={f.value} onChange={(e) => setF({ ...f, value: e.target.value })} />}</Field>
        <Field label={tr('Title')} className="sm:col-span-2">{(id) => <Input id={id} value={f.title} maxLength={200} placeholder={tr(label) || tr('What are you quoting?')} onChange={(e) => setF({ ...f, title: e.target.value })} />}</Field>
        <Field label={tr('Expected close (optional)')}>{(id) => <Input id={id} type="date" value={f.expected_close} onChange={(e) => setF({ ...f, expected_close: e.target.value })} />}</Field>
        {members.length > 1 && <Field label={tr('Owner')}>{(id) => <Select id={id} value={f.owner_id} onChange={(e) => setF({ ...f, owner_id: e.target.value })}><option value="">{tr('Nobody')}</option>{members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</Select>}</Field>}
      </div>
      {state.error && <div className="mt-3"><ErrorNote>{tr(state.error)}</ErrorNote></div>}
    </Dialog>
  );
}
