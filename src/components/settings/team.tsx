'use client';
import { Check, Copy } from 'lucide-react';
import { useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { date, dateTime } from '@/lib/format';
import type { Role } from '@/lib/permissions';
import { useViewer } from '../shell';
import { Button, Dialog, ErrorNote, Field, Input, Select, Skeleton, useToast } from '../ui';
import { Section } from './settings';

const ROLE: Record<Role, { label: string; help: string }> = {
  owner: { label: 'Owner', help: 'Everything, including deleting the workspace' }, admin: { label: 'Administrator', help: 'Everything except managing owners' }, manager: { label: 'Manager', help: 'Leads, exports, portfolio and schedules' },
  sales: { label: 'Sales', help: 'Works on leads, drafts and concepts' }, viewer: { label: 'Viewer', help: 'Can look but not change anything' }
};
interface Member { id: string; name: string; email: string; role: Role }
interface Invite { id: string; email: string; role: Role; expires_at: string }

export function TeamTab() {
  const me = useViewer();
  const toast = useToast();
  const write = me.can('team.write');
  const members = useApi<{ items: Member[] }>('/api/members');
  const invites = useApi<{ items: Invite[] }>(write ? '/api/invites' : null);
  const [email, setEmail] = useState('');
  const [role, setRole] = useState<Role>('sales');
  const [link, setLink] = useState<{ url: string; email: string } | null>(null);
  const [reset, setReset] = useState<{ url: string; name: string } | null>(null);
  const [copied, setCopied] = useState(false);
  const [removing, setRemoving] = useState<Member | null>(null);
  const act = async (fn: () => Promise<unknown>, done: string) => {
    try { await fn(); toast(done); void members.mutate(); void invites.mutate(); } catch (e) { toast(errorText(e), { tone: 'error' }); }
  };
  return (
    <>
      <Section title="People">
        {members.error ? <ErrorNote onRetry={() => members.mutate()}>{errorText(members.error)}</ErrorNote> : !members.data ? <Skeleton className="h-24" /> : (
          <ul>{members.data.items.map((m) => (
            <li key={m.id} className="flex flex-wrap items-center gap-x-4 gap-y-2 border-t border-line py-2.5 first:border-t-0">
              <span className="min-w-0 flex-1 basis-48"><span className="block truncate text-sm font-medium">{m.name}{m.id === me.userId && <span className="font-normal text-fg-3"> (you)</span>}</span><span className="block truncate text-xs text-fg-3">{m.email}</span></span>
              {write && (me.role === 'owner' || m.role !== 'owner') ? (
                <>
                  <Select aria-label={`Role of ${m.name}`} value={m.role} className="w-40" onChange={(e) => act(() => api(`/api/members/${m.id}`, { method: 'PATCH', body: { role: e.target.value } }), `${m.name} is now ${ROLE[e.target.value as Role].label.toLowerCase()}.`)}>{(Object.keys(ROLE) as Role[]).filter((r) => r !== 'owner' || me.role === 'owner').map((r) => <option key={r} value={r}>{ROLE[r].label}</option>)}</Select>
                  {m.id !== me.userId && <Button size="sm" variant="ghost" onClick={async () => {
                    try { setReset({ ...(await api<{ url: string }>(`/api/members/${m.id}/reset`, { method: 'POST' })), name: m.name }); } catch (x) { toast(errorText(x), { tone: 'error' }); }
                  }}>Reset password</Button>}
                  <Button size="sm" variant="ghost" onClick={() => setRemoving(m)}>Remove</Button>
                </>
              ) : <span className="text-sm text-fg-2">{ROLE[m.role].label}</span>}
            </li>
          ))}</ul>
        )}
      </Section>
      {write && (
        <Section title="Invite someone" text="You get a link to pass on yourself. KODE SCOUT does not send it. The link works once, for seven days.">
          <form className="grid items-end gap-3 sm:grid-cols-[minmax(0,1fr)_12rem_auto]" onSubmit={async (e) => {
            e.preventDefault();
            try { const r = await api<{ url: string }>('/api/invites', { body: { email, role } }); setLink({ url: r.url, email }); setCopied(false); setEmail(''); void invites.mutate(); } catch (x) { toast(errorText(x), { tone: 'error' }); }
          }}>
            <Field label="Email">{(id) => <Input id={id} type="email" required value={email} onChange={(e) => setEmail(e.target.value)} />}</Field>
            <Field label="Role">{(id) => <Select id={id} value={role} onChange={(e) => setRole(e.target.value as Role)}>{(Object.keys(ROLE) as Role[]).filter((r) => r !== 'owner').map((r) => <option key={r} value={r}>{ROLE[r].label}</option>)}</Select>}</Field>
            <Button type="submit" variant="primary">Create link</Button>
          </form>
          <p className="mt-2 text-xs text-fg-3">{ROLE[role].label}: {ROLE[role].help.toLowerCase()}.</p>
          {link && (
            <div className="mt-4 rounded-md border border-line-strong bg-coal p-3">
              <p className="mb-2 text-xs text-fg-3">Link for {link.email}. It is shown only now.</p>
              <div className="flex gap-2"><Input readOnly aria-label="Invitation link" value={link.url} onFocus={(e) => e.target.select()} /><Button onClick={async () => { try { await navigator.clipboard.writeText(link.url); setCopied(true); } catch { toast('Copying is blocked. Select the link and copy it.', { tone: 'error' }); } }}>{copied ? <Check className="size-4" /> : <Copy className="size-4" />}{copied ? 'Copied' : 'Copy'}</Button></div>
            </div>
          )}
          {!!invites.data?.items.length && <ul className="mt-4">{invites.data.items.map((i) => <li key={i.id} className="flex items-center justify-between gap-4 border-t border-line py-2 text-sm"><span className="min-w-0"><span className="block truncate">{i.email}</span><span className="text-xs text-fg-3">{ROLE[i.role].label}, open until {date(i.expires_at, me.org.timezone)}</span></span><Button size="sm" variant="ghost" onClick={() => act(() => api(`/api/invites/${i.id}`, { method: 'DELETE' }), 'Invitation withdrawn.')}>Withdraw</Button></li>)}</ul>}
        </Section>
      )}
      <Dialog open={!!reset} onClose={() => setReset(null)} size="sm" title={`New password for ${reset?.name ?? ''}`} footer={<Button onClick={() => setReset(null)}>Done</Button>}>
        <p className="mb-3 text-sm text-fg-2">Give this link to {reset?.name} yourself. It works once, for one day, and is shown only now. Their current password keeps working until they choose a new one.</p>
        <Input readOnly aria-label="Password link" value={reset?.url ?? ''} onFocus={(e) => e.target.select()} />
      </Dialog>
      <Dialog open={!!removing} onClose={() => setRemoving(null)} size="sm" title={`Remove ${removing?.name ?? ''}?`} footer={<><Button onClick={() => setRemoving(null)}>Keep them</Button><Button variant="danger" onClick={() => { const m = removing!; setRemoving(null); void act(() => api(`/api/members/${m.id}`, { method: 'DELETE' }), `${m.name} was removed.`); }}>Remove</Button></>}>
        <p className="text-sm text-fg-2">They lose access at once. Their leads and open follow-ups become unassigned. Their notes stay.</p>
      </Dialog>
    </>
  );
}

interface Entry { id: string; action: string; entity: string | null; entity_id: string | null; meta: Record<string, unknown>; at: string; user_name: string | null; business_name: string | null }
const words = (a: string) => { const t = a.replace(/[._]/g, ' '); return t[0]!.toUpperCase() + t.slice(1); };
export function AuditTab() {
  const { org } = useViewer();
  const [stack, setStack] = useState<string[]>([]);
  const { data, error, isLoading, mutate } = useApi<{ items: Entry[] }>(`/api/audit${stack.length ? `?before=${stack.at(-1)}` : ''}`);
  return (
    <Section title="Audit log" text="Who changed what. Entries cannot be edited.">
      {error ? <ErrorNote onRetry={() => mutate()}>{errorText(error)}</ErrorNote> : !data ? <Skeleton className="h-60" /> : !data.items.length ? <p className="text-sm text-fg-3">No entries.</p> : (
        <ul>{data.items.map((e) => {
          const detail = Object.entries(e.meta ?? {}).filter(([k, v]) => k !== 'business' && v !== null && typeof v !== 'object').map(([k, v]) => `${k.replace(/_/g, ' ')}: ${v}`).join(', ');
          return <li key={e.id} className="grid gap-x-4 border-t border-line py-2 text-sm first:border-t-0 sm:grid-cols-[10rem_minmax(0,1fr)_9rem]"><span className="text-xs leading-5 text-fg-3">{dateTime(e.at, org.timezone)}</span><span className="min-w-0"><span className="block truncate">{words(e.action)}{e.business_name && <span className="text-fg-3">, {e.business_name}</span>}</span>{detail && <span className="block truncate text-xs text-fg-3">{detail}</span>}</span><span className="truncate text-xs leading-5 text-fg-2 sm:text-right">{e.user_name ?? 'System'}</span></li>;
        })}</ul>
      )}
      <div className="mt-4 flex gap-2">{!!stack.length && <Button size="sm" onClick={() => setStack(stack.slice(0, -1))}>Newer</Button>}{data?.items.length === 50 && <Button size="sm" busy={isLoading} onClick={() => setStack([...stack, data.items.at(-1)!.id])}>Older</Button>}</div>
    </Section>
  );
}
