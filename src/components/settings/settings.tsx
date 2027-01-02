'use client';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useState, type ReactNode } from 'react';
import { CATALOGUE } from '@/lib/catalogue';
import { api, errorText, useApi } from '@/lib/client';
import { STATE_NAMES } from '@/lib/format';
import { FACTOR_DEFS, type OrgSettings } from '@/lib/settings';
import { useViewer } from '../shell';
import { Button, Checkbox, cx, ErrorNote, Field, Input, PageHeader, Panel, Skeleton, Tabs, Textarea, useToast } from '../ui';
import { AccountTab } from './account';
import { DataTab } from './data';
import { AuditTab, TeamTab } from './team';
import { useTr } from '../i18n';

interface Loaded { org: { name: string; country: string; currency: string; timezone: string }; settings: OrgSettings }
type Sections = Partial<Pick<OrgSettings, 'weights' | 'territory' | 'outreach' | 'ai' | 'retention' | 'priceOverrides' | 'acquisitionCostPerMonth'>>;
export type Save = (b: { name?: string; timezone?: string; settings?: Sections }) => Promise<boolean>;
type TabId = 'scoring' | 'outreach' | 'team' | 'data' | 'workspace' | 'account' | 'audit';

export function SettingsView() {
  const tr = useTr();
  const { can } = useViewer();
  const router = useRouter();
  const path = usePathname();
  const params = useSearchParams();
  const toast = useToast();
  const { data, error, mutate } = useApi<Loaded>('/api/settings');
  const write = can('settings.write');
  const tabs: { id: TabId; label: string }[] = [
    { id: 'scoring', label: tr('Scoring') }, { id: 'outreach', label: tr('Outreach') }, { id: 'team', label: tr('Team') }, { id: 'data', label: tr('Data sources and AI') }, { id: 'workspace', label: tr('Workspace') }, { id: 'account', label: tr('Your account') },
    ...(can('audit.read') ? [{ id: 'audit' as const, label: tr('Audit log') }] : [])
  ];
  const tab = tabs.find((t) => t.id === params.get('tab'))?.id ?? 'scoring';
  const save: Save = async (body) => {
    try {
      const r = await api<{ rescoring: boolean }>('/api/settings', { method: 'PATCH', body });
      toast(r.rescoring ? tr('Saved. Scores are being updated in the background.') : tr('Saved.'));
      await mutate();
      if (body.name) router.refresh();
      return true;
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); return false; }
  };
  return (
    <>
      <PageHeader title={tr('Settings')} description={write ? undefined : tr('Only owners and administrators can change workspace settings.')} />
      <Tabs label={tr('Settings')} value={tab} onChange={(t) => router.replace(`${path}?tab=${t}`)} items={tabs} />
      <div className="mt-5 max-w-4xl">
        {error ? <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote> : !data ? <Skeleton className="h-80" /> : (<>
            {tab === 'scoring' && <><Weights key={JSON.stringify(data.settings.weights)} value={data.settings.weights} save={save} write={write} /><Territory key={data.settings.territory.join()} value={data.settings.territory} save={save} write={write} /><Prices key={JSON.stringify(data.settings.priceOverrides)} value={data.settings.priceOverrides} currency={data.org.currency} save={save} write={write} /></>}
            {tab === 'outreach' && <Outreach settings={data.settings} save={save} write={write} />}
            {tab === 'team' && <TeamTab />}
            {tab === 'data' && <DataTab settings={data.settings} save={save} write={write} />}
            {tab === 'workspace' && <Workspace data={data} save={save} write={write} />}
            {tab === 'account' && <AccountTab />}
            {tab === 'audit' && <AuditTab />}
          </>)}
      </div>
    </>
  );
}

export const Section = ({ title, text, children, action }: { title: string; text?: ReactNode; children: ReactNode; action?: ReactNode }) => (
  <Panel title={title} action={action} className="mb-4">{text && <p className="mb-4 max-w-2xl text-sm text-fg-3">{text}</p>}{children}</Panel>
);
export function SaveRow({ write, dirty, onSave, extra }: { write: boolean; dirty: boolean; onSave: () => Promise<unknown>; extra?: ReactNode }) {
  const tr = useTr();
  const [busy, setBusy] = useState(false);
  if (!write) return null;
  return <div className="mt-4 flex flex-wrap items-center gap-2 border-t border-line pt-4"><Button variant="primary" busy={busy} disabled={!dirty} onClick={async () => { setBusy(true); await onSave(); setBusy(false); }}>{tr('Save changes')}</Button>{extra}</div>;
}
export const whole = (v: string, min: number, max: number) => Math.max(min, Math.min(max, Math.round(Number(v) || 0)));

function Weights({ value, save, write }: { value: OrgSettings['weights']; save: Save; write: boolean }) {
  const tr = useTr();
  const [w, setW] = useState(value);
  const total = Object.values(w).reduce((s, x) => s + x, 0);
  return (
    <Section title={tr('Opportunity score')} text={tr('Each factor adds points in proportion to its weight. Factors with no evidence are left out of the sum rather than counted as zero, and lower the confidence instead. The score ranks leads by evidence of need. It is not a chance of purchase.')}>
      <ul>
        {FACTOR_DEFS.map((f) => (
          <li key={f.id} className="grid items-center gap-x-6 gap-y-1 border-t border-line py-2.5 first:border-t-0 sm:grid-cols-[minmax(0,1fr)_14rem_3rem_3rem]">
            <label htmlFor={`w-${f.id}`} className="text-sm">{tr(f.label)}<span className="block text-xs text-fg-3">{tr(f.help)}</span></label>
            <input id={`w-${f.id}`} type="range" min={0} max={50} step={1} disabled={!write} value={w[f.id]} onChange={(e) => setW({ ...w, [f.id]: Number(e.target.value) })} className="w-full" />
            <span className="tnum text-sm max-sm:hidden sm:text-right">{w[f.id]}</span>
            <span className="tnum text-xs text-fg-3 sm:text-right">{total ? Math.round((w[f.id] / total) * 100) : 0}%</span>
          </li>
        ))}
      </ul>
      <SaveRow write={write} dirty={JSON.stringify(w) !== JSON.stringify(value)} onSave={() => save({ settings: { weights: w } })} extra={<Button variant="ghost" onClick={() => setW(Object.fromEntries(FACTOR_DEFS.map((f) => [f.id, f.weight])) as OrgSettings['weights'])}>{tr('Use the defaults')}</Button>} />
    </Section>
  );
}
function Territory({ value, save, write }: { value: string[]; save: Save; write: boolean }) {
  const tr = useTr();
  const [t, setT] = useState(value);
  return (
    <Section title={tr('Territory')} text={tr('Leads in these states score a little higher. Leave all unticked to treat the whole country the same.')}>
      <div className="grid grid-cols-2 gap-x-4 gap-y-2.5 sm:grid-cols-4">{Object.entries(STATE_NAMES).map(([k, v]) => <Checkbox key={k} label={tr(v)} disabled={!write} checked={t.includes(k)} onChange={(e) => setT(e.target.checked ? [...t, k] : t.filter((x) => x !== k))} />)}</div>
      <SaveRow write={write} dirty={[...t].sort().join() !== [...value].sort().join()} onSave={() => save({ settings: { territory: t } })} />
    </Section>
  );
}
function Prices({ value, currency, save, write }: { value: OrgSettings['priceOverrides']; currency: string; save: Save; write: boolean }) {
  const tr = useTr();
  const [p, setP] = useState<Record<string, { low: string; high: string }>>(Object.fromEntries(Object.entries(value).map(([k, x]) => [k, { low: String(x.low), high: String(x.high) }])));
  const set = (id: string, side: 'low' | 'high', v: string) => {
    const base = CATALOGUE.find((x) => x.id === id)!;
    setP({ ...p, [id]: { low: String(base.low), high: String(base.high), ...p[id], [side]: v } });
  };
  const clean = Object.fromEntries(Object.entries(p).filter(([, x]) => x.low !== '' && x.high !== '').map(([k, x]) => [k, { low: Number(x.low) || 0, high: Number(x.high) || 0 }]));
  return (
    <Section title={tr('Price ranges')} text={tr('Used for the suggested scope on each lead, in {0}. The starting values come from the KODE Studio price list.', currency)}>
      <ul>
        {CATALOGUE.map((c) => {
          const o = p[c.id];
          return (
            <li key={c.id} className="grid grid-cols-[minmax(0,1fr)_6rem_6rem] items-center gap-3 border-t border-line py-2 first:border-t-0">
              <span className="min-w-0 text-sm">{tr(c.name.en)}<span className="block text-xs text-fg-3">{o ? <>{tr('Default {0}', tr.moneyRange(c.low, c.high, currency))}{write && <> <button type="button" className="underline hover:text-fg" onClick={() => setP(Object.fromEntries(Object.entries(p).filter(([k]) => k !== c.id)))}>{tr('Reset')}</button></>}</> : tr('Default')}</span></span>
              <Input aria-label={tr('{0}, from', tr(c.name.en))} type="number" min={0} disabled={!write} value={o?.low ?? c.low} onChange={(e) => set(c.id, 'low', e.target.value)} />
              <Input aria-label={tr('{0}, to', tr(c.name.en))} type="number" min={0} disabled={!write} value={o?.high ?? c.high} onChange={(e) => set(c.id, 'high', e.target.value)} />
            </li>
          );
        })}
      </ul>
      <SaveRow write={write} dirty={JSON.stringify(clean) !== JSON.stringify(value)} onSave={() => save({ settings: { priceOverrides: clean } })} />
    </Section>
  );
}

function Outreach({ settings, save, write }: { settings: OrgSettings; save: Save; write: boolean }) {
  const tr = useTr();
  const [o, setO] = useState(settings.outreach);
  return (
    <>
      <Section title={tr('Sender and limits')} text={tr('KODE SCOUT writes drafts and never sends them. These limits stop you from drafting too many messages to the same business.')}>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={tr('Your name in messages')} hint={tr('Left empty, drafts show a gap to fill in.')}>{(id) => <Input id={id} disabled={!write} maxLength={80} value={o.senderName} onChange={(e) => setO({ ...o, senderName: e.target.value })} />}</Field>
          <Field label={tr('Days between messages to one business')} hint={tr('0 to 90')}>{(id) => <Input id={id} type="number" min={0} max={90} disabled={!write} value={o.minDaysBetween} onChange={(e) => setO({ ...o, minDaysBetween: whole(e.target.value, 0, 90) })} />}</Field>
          <Field label={tr('Email signature')}>{(id) => <Textarea id={id} disabled={!write} maxLength={400} value={o.signature} onChange={(e) => setO({ ...o, signature: e.target.value })} />}</Field>
          <Field label={tr('Messages without a reply before stopping')} hint={tr('1 to 10')}>{(id) => <Input id={id} type="number" min={1} max={10} disabled={!write} value={o.maxUnanswered} onChange={(e) => setO({ ...o, maxUnanswered: whole(e.target.value, 1, 10) })} />}</Field>
        </div>
        <SaveRow write={write} dirty={JSON.stringify(o) !== JSON.stringify(settings.outreach)} onSave={() => save({ settings: { outreach: o } })} />
      </Section>
      <Suppressions />
    </>
  );
}
interface Suppression { id: string; kind: 'phone' | 'email' | 'domain'; value: string; reason: string | null }
function Suppressions() {
  const tr = useTr();
  const { can } = useViewer();
  const toast = useToast();
  const { data, error, mutate } = useApi<{ items: Suppression[] }>('/api/suppressions');
  const [value, setValue] = useState('');
  const [busy, setBusy] = useState(false);
  const kind = value.includes('@') ? 'email' : /^[+\d\s()-]+$/.test(value) && /\d/.test(value) ? 'phone' : 'domain';
  return (
    <Section title={tr('Do not contact')} text={tr('Phone numbers, email addresses and websites that must not be written to. Every lead that uses one is stopped, and so are new leads found later.')}>
      {can('leads.write') && (<form className="mb-3 flex gap-2" onSubmit={async (e) => {
          e.preventDefault();
          setBusy(true);
          try { const r = await api<{ stopped: number }>('/api/suppressions', { body: { kind, value } }); toast(r.stopped ? tr('Added. {0} lead{1} moved to Do not contact.', r.stopped, r.stopped === 1 ? '' : 's') : tr('Added.')); setValue(''); void mutate(); } catch (x) { toast(tr(errorText(x)), { tone: 'error' }); }
          setBusy(false);
        }}>
          <Input aria-label={tr('Phone, email or website')} placeholder={tr('Phone, email or website')} value={value} onChange={(e) => setValue(e.target.value)} className="max-w-sm" />
          <Button type="submit" busy={busy} disabled={value.trim().length < 3}>{tr('Add')}</Button>
        </form>)}
      {error ? <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote> : !data ? <Skeleton className="h-12" /> : !data.items.length ? <p className="text-sm text-fg-3">{tr('The list is empty.')}</p> : (<ul className="max-h-80 overflow-y-auto">{data.items.map((s) => (
          <li key={s.id} className="flex items-center justify-between gap-4 border-t border-line py-2 text-sm"><span className="min-w-0"><span className="block truncate">{s.value}</span>{s.reason && <span className="block truncate text-xs text-fg-3">{tr(s.reason)}</span>}</span>
            {can('leads.delete') && <Button size="sm" variant="ghost" aria-label={tr('Remove {0}', s.value)} onClick={async () => { try { await api(`/api/suppressions/${s.id}`, { method: 'DELETE' }); toast(tr('Removed. Leads that were stopped stay stopped until you change their stage.')); void mutate(); } catch (x) { toast(tr(errorText(x)), { tone: 'error' }); } }}>{tr('Remove')}</Button>}</li>
        ))}</ul>)}
    </Section>
  );
}

function Workspace({ data, save, write }: { data: Loaded; save: Save; write: boolean }) {
  const tr = useTr();
  const { role } = useViewer();
  const [name, setName] = useState(data.org.name);
  const [tz, setTz] = useState(data.org.timezone);
  const [r, setR] = useState(data.settings.retention);
  const [cost, setCost] = useState(data.settings.acquisitionCostPerMonth === null ? '' : String(data.settings.acquisitionCostPerMonth));
  return (
    <>
      <Section title={tr('Workspace')}>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={tr('Name')}>{(id) => <Input id={id} disabled={!write} maxLength={120} value={name} onChange={(e) => setName(e.target.value)} />}</Field>
          <Field label={tr('Time zone')} hint={tr('For example Asia/Kuala_Lumpur')}>{(id) => <Input id={id} disabled={!write} value={tz} onChange={(e) => setTz(e.target.value)} />}</Field>
          <Field label={tr('Other cost of finding leads, per month ({0})', data.org.currency)} hint={tr('Ads, staff or lists. Used only for cost per customer in Analytics. Leave empty if unknown.')}>{(id) => <Input id={id} type="number" min={0} disabled={!write} value={cost} onChange={(e) => setCost(e.target.value)} />}</Field>
        </div>
        <SaveRow write={write} dirty={name !== data.org.name || tz !== data.org.timezone || (cost === '' ? null : Number(cost)) !== data.settings.acquisitionCostPerMonth} onSave={() => save({ name: name === data.org.name ? undefined : name, timezone: tz === data.org.timezone ? undefined : tz, settings: { acquisitionCostPerMonth: cost === '' ? null : Math.max(0, Number(cost) || 0) } })} />
      </Section>
      <Section title={tr('How long data is kept')} text={tr('Clean-up runs once a day. Leads that anyone has worked on are never removed automatically.')}>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={tr('Remove untouched leads after (days)')} hint={tr('0 keeps them')}>{(id) => <Input id={id} type="number" min={0} max={3650} disabled={!write} value={r.untouchedDays} onChange={(e) => setR({ ...r, untouchedDays: whole(e.target.value, 0, 3650) })} />}</Field>
          <Field label={tr('Keep the audit log for (days)')} hint={tr('30 to 3650')}>{(id) => <Input id={id} type="number" min={30} max={3650} disabled={!write} value={r.auditDays} onChange={(e) => setR({ ...r, auditDays: whole(e.target.value, 0, 3650) })} />}</Field>
        </div>
        <SaveRow write={write} dirty={JSON.stringify(r) !== JSON.stringify(data.settings.retention)} onSave={() => save({ settings: { retention: { ...r, auditDays: Math.max(30, r.auditDays) } } })} />
      </Section>
      {write && <Section title={tr('Export everything')} text={tr('One JSON file with every record in this workspace. Screenshots and attachments are listed but not included.')}><a href="/api/workspace/export" className={cx('text-sm underline hover:text-fg')} download>{tr('Download the export')}</a></Section>}
      {role === 'owner' && <DeleteWorkspace name={data.org.name} />}
    </>
  );
}
function DeleteWorkspace({ name }: { name: string }) {
  const tr = useTr();
  const toast = useToast();
  const [confirm, setConfirm] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  return (
    <Section title={tr('Delete this workspace')} text={tr('Removes every lead, note, file and setting for everyone in the workspace, at once. This cannot be undone. Download the export first if you may need the data.')}>
      <form className="grid items-end gap-4 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]" onSubmit={async (e) => {
        e.preventDefault(); setBusy(true);
        try { await api('/api/workspace', { method: 'DELETE', body: { confirm, password } }); location.assign('/login'); } catch (x) { toast(tr(errorText(x)), { tone: 'error' }); setBusy(false); }
      }}>
        <Field label={tr('Type "{0}"', name)}>{(id) => <Input id={id} value={confirm} autoComplete="off" onChange={(e) => setConfirm(e.target.value)} />}</Field>
        <Field label={tr('Your password')}>{(id) => <Input id={id} type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} />}</Field>
        <Button type="submit" variant="danger" busy={busy} disabled={confirm.trim() !== name || !password}>{tr('Delete everything')}</Button>
      </form>
    </Section>
  );
}
