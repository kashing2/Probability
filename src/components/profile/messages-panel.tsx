'use client';
import { Check, Copy, ExternalLink, Pencil, Trash2 } from 'lucide-react';
import { useState } from 'react';
import type { EvidenceItem } from '@/lib/intel';
import { api, errorText, useApi } from '@/lib/client';
import { CHANNELS, isSpoken, LANGUAGES, TONES, type Channel, type Language, type Tone } from '@/lib/messages';
import type { OutreachPolicy } from '@/lib/outreach';
import type { Business } from '@/lib/types';
import { Badge, Button, buttonClass, Checkbox, Dialog, Empty, ErrorNote, Field, IconButton, Input, Panel, Select, Skeleton, Textarea, useToast } from '../ui';
import { useViewer } from '../shell';
import { useTr } from '../i18n';

interface Message {
  id: string; channel: Channel; language: Language; tone: Tone; subject: string | null; body: string; evidence: EvidenceItem[]; engine: string; model: string | null;
  status: 'draft' | 'approved' | 'sent'; approved_at: string | null; sent_at: string | null; created_at: string; open_url: string | null; note?: string;
}
const STATUS = { draft: { label: 'Draft', color: '#b08a4a' }, approved: { label: 'Approved, not sent', color: '#6d7ff2' }, sent: { label: 'Recorded as sent', color: '#3fb27f' } };
const name = (list: readonly { id: string; label: string }[], id: string) => list.find((x) => x.id === id)?.label ?? id;

export function MessagesPanel({ business: b, onChange }: { business: Business; onChange: () => void }) {
  const tr = useTr();
  const { can } = useViewer();
  const toast = useToast();
  const path = `/api/businesses/${b.id}/messages`;
  const { data, error, isLoading, mutate } = useApi<{ policy: OutreachPolicy; items: Message[] }>(path);
  const suggested: Channel = b.whatsapp_url || b.phone ? 'whatsapp' : b.email ? 'email' : (b.socials.find((s) => s.network === 'instagram' || s.network === 'facebook')?.network as Channel) ?? 'visit';
  const [channel, setChannel] = useState<Channel>(suggested);
  const [language, setLanguage] = useState<Language>('en');
  const [tone, setTone] = useState<Tone>('friendly');
  const [concept, setConcept] = useState('');
  const [project, setProject] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [editing, setEditing] = useState<Message | null>(null);
  const [approving, setApproving] = useState<Message | null>(null);
  const act = async (key: string, fn: () => Promise<unknown>, done?: string) => {
    setBusy(key);
    try { await fn(); await mutate(); if (done) toast(done); return true; } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); return false; } finally { setBusy(null); }
  };
  const write = () => act('write', async () => {
    const m = await api<Message>(path, { body: { channel, language, tone, concept_url: concept.trim() || null, include_project: project } });
    if (m.note) toast(m.note);
  });
  const reachable: Record<Channel, boolean> = { whatsapp: !!(b.whatsapp_url || b.phone), email: !!b.email, phone: !!b.phone, visit: !!b.address || b.lat !== null, instagram: b.socials.some((s) => s.network === 'instagram'), facebook: b.socials.some((s) => s.network === 'facebook') };
  const policy = data?.policy;
  return (
    <div className="flex flex-col gap-4">
      {policy && !policy.allowed && (<p role="status" className="rounded-md border border-[#4d3a14] bg-[#1d170b] px-3 py-2 text-sm text-[#e6c37a]">{tr(policy.reason)}{policy.next_at ? ` ${tr.date(policy.next_at)}.` : ''}</p>)}
      {can('leads.write') && !b.do_not_contact && (<Panel title={tr('New draft')}>
          <div className="grid gap-3 sm:grid-cols-3">
            <Field label={tr('Channel')} hint={reachable[channel] ? undefined : tr('Nothing is published for this channel.')}>{(id) => <Select id={id} value={channel} onChange={(e) => setChannel(e.target.value as Channel)}>{CHANNELS.map((c) => <option key={c.id} value={c.id}>{tr(c.label)}</option>)}</Select>}</Field>
            <Field label={tr('Language')}>{(id) => <Select id={id} value={language} onChange={(e) => setLanguage(e.target.value as Language)}>{LANGUAGES.map((c) => <option key={c.id} value={c.id}>{tr(c.label)}</option>)}</Select>}</Field>
            <Field label={tr('Tone')}>{(id) => <Select id={id} value={tone} onChange={(e) => setTone(e.target.value as Tone)}>{TONES.map((c) => <option key={c.id} value={c.id}>{tr(c.label)}</option>)}</Select>}</Field>
          </div>
          {!isSpoken(channel) && (<details className="mt-3 text-sm">
              <summary className="cursor-pointer text-fg-3 hover:text-fg">{tr('Add a concept or project link')}</summary>
              <div className="mt-3 flex flex-col gap-3">
                <Field label={tr('Private concept link')} hint={tr('Create one under Concepts and paste it here.')}>{(id) => <Input id={id} value={concept} onChange={(e) => setConcept(e.target.value)} placeholder="https://" inputMode="url" />}</Field>
                <Checkbox label={tr('Mention a matching portfolio project, if one has permission to be shown')} checked={project} onChange={(e) => setProject(e.target.checked)} />
              </div>
            </details>)}
          <div className="mt-4 flex flex-wrap items-center gap-3">
            <Button variant="primary" busy={busy === 'write'} onClick={write}>{isSpoken(channel) ? tr('Write the notes') : tr('Write a draft')}</Button>
            <p className="text-xs text-fg-3">{tr('Nothing is sent. You approve the text, then send it from your own app.')}</p>
          </div>
        </Panel>)}
      {error ? <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote> : isLoading ? <Skeleton className="h-40" /> : !data?.items.length ? <div className="panel"><Empty title={tr('No drafts yet')}>{tr('Drafts use only facts on record about this business.')}</Empty></div> : (data.items.map((m) => (
          <article key={m.id} className="panel" aria-label={`${name(CHANNELS, m.channel)} ${STATUS[m.status].label}`}>
            <header className="flex flex-wrap items-center gap-2 border-b border-line px-4 py-2">
              <h3 className="text-sm">{tr(name(CHANNELS, m.channel))}</h3>
              <Badge color={STATUS[m.status].color}>{tr(STATUS[m.status].label)}</Badge>
              <span className="text-xs text-fg-3">{tr(name(LANGUAGES, m.language))}, {tr(name(TONES, m.tone).toLowerCase())}, {m.engine === 'rules' ? tr('built-in template') : tr('written by {0}', m.model ?? m.engine)}, {tr.dateTime(m.sent_at ?? m.created_at)}</span>
              <span className="ml-auto flex">
                <IconButton label={tr('Copy text')} onClick={async () => { await navigator.clipboard.writeText([m.subject, m.body].filter(Boolean).join('\n\n')); toast(tr('Copied.')); }}><Copy /></IconButton>
                {m.status !== 'sent' && can('leads.write') && <IconButton label={tr('Edit')} onClick={() => setEditing(m)}><Pencil /></IconButton>}
                {m.status !== 'sent' && can('leads.write') && <IconButton label={tr('Discard')} onClick={() => act(m.id, () => api(`/api/messages/${m.id}`, { body: { action: 'discard' } }), tr('Draft discarded.'))}><Trash2 /></IconButton>}
              </span>
            </header>
            <div className="px-4 py-3">
              {m.subject && <p className="mb-2 text-sm font-medium">{m.subject}</p>}
              <p lang={m.language === 'manglish' ? 'en' : m.language === 'zh' ? 'zh-Hans' : m.language} className="max-w-[68ch] whitespace-pre-wrap text-sm leading-6 text-fg-2">{m.body}</p>
              {!!m.evidence.length && <p className="mt-3 text-xs text-fg-3">{tr('Based on: {0}', m.evidence.map((e) => `${e.statement} (${e.source}${e.at ? `, ${tr.date(e.at)}` : ''})`).join(' '))}</p>}
              {m.status !== 'sent' && can('leads.write') && (<div className="mt-4 flex flex-wrap items-center gap-2">
                  {m.status === 'draft' ? <Button size="sm" variant="primary" disabled={!policy?.allowed} onClick={() => setApproving(m)}>{tr('Approve')}</Button> : (<>
                      {m.open_url && <a href={m.open_url} target="_blank" rel="noopener noreferrer" className={buttonClass('primary', 'sm')}>{tr('Open in {0}', m.channel === 'phone' ? tr('dialler') : tr(name(CHANNELS, m.channel)))}<ExternalLink className="size-3" /></a>}
                      <Button size="sm" busy={busy === m.id} disabled={!policy?.allowed} onClick={async () => { if (await act(m.id, () => api(`/api/messages/${m.id}`, { body: { action: 'sent' } }), tr('Recorded on the timeline.'))) onChange(); }}><Check className="size-3.5" />{isSpoken(m.channel) ? tr('I did this') : tr('I sent this')}</Button>
                      {!m.open_url && !isSpoken(m.channel) && policy?.allowed && <span className="text-xs text-fg-3">{tr('No published contact for this channel, so copy the text instead.')}</span>}
                      {(m.channel === 'instagram' || m.channel === 'facebook') && m.open_url && <span className="text-xs text-fg-3">{tr('Copy the text first, then paste it in the chat.')}</span>}
                    </>)}
                </div>)}
            </div>
          </article>
        )))}
      {editing && <Edit message={editing} onClose={() => setEditing(null)} onSave={async (p) => { if (await act(editing.id, () => api(`/api/messages/${editing.id}`, { method: 'PATCH', body: p }), editing.status === 'approved' ? tr('Saved. It needs approval again.') : tr('Saved.'))) setEditing(null); }} />}
      <Dialog open={!!approving} onClose={() => setApproving(null)} title={tr('Approve this text?')} size="sm"
        footer={<><Button onClick={() => setApproving(null)}>{tr('Not yet')}</Button><Button variant="primary" busy={!!approving && busy === approving.id} onClick={async () => { if (approving && (await act(approving.id, () => api(`/api/messages/${approving.id}`, { body: { action: 'approve' } })))) setApproving(null); }}>{tr('Approve')}</Button></>}>
        <p className="text-sm text-fg-2">{tr('Approve only after you have read it and checked that what it says about {0} is still true. Approval is recorded with your name. Nothing is sent.', b.name)}</p>
        {approving?.channel === 'whatsapp' && <p className="mt-3 text-sm text-fg-3">{tr('The number is taken from public business information. It may not use WhatsApp.')}</p>}
      </Dialog>
    </div>
  );
}

function Edit({ message, onClose, onSave }: { message: Message; onClose: () => void; onSave: (p: { subject?: string; body: string }) => void }) {
  const tr = useTr();
  const [subject, setSubject] = useState(message.subject ?? '');
  const [body, setBody] = useState(message.body);
  return (
    <Dialog open onClose={onClose} title={tr('Edit text')} size="lg" footer={<Button variant="primary" disabled={!body.trim()} onClick={() => onSave({ ...(message.channel === 'email' ? { subject } : {}), body })}>{tr('Save')}</Button>}>
      <div className="flex flex-col gap-3">
        {message.channel === 'email' && <Field label={tr('Subject')}>{(id) => <Input id={id} value={subject} maxLength={200} onChange={(e) => setSubject(e.target.value)} />}</Field>}
        <Field label={tr('Text')}>{(id) => <Textarea id={id} value={body} maxLength={6000} rows={14} onChange={(e) => setBody(e.target.value)} />}</Field>
      </div>
    </Dialog>
  );
}
