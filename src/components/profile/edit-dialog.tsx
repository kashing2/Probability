'use client';
import { useState, type FormEvent } from 'react';
import { api, errorText } from '@/lib/client';
import { STATE_NAMES } from '@/lib/format';
import { WEBSITE_STATUS } from '@/lib/stages';
import { INDUSTRIES } from '@/lib/taxonomy';
import type { Business } from '@/lib/types';
import { Button, Dialog, ErrorNote, Field, Input, Select } from '../ui';

const TEXT: [keyof Business & string, string, string?][] = [['trading_name', 'Trading name'], ['website_url', 'Website'], ['phone', 'Business phone'], ['email', 'Business email'], ['whatsapp_url', 'WhatsApp link', 'Starts with https://wa.me/'], ['address', 'Address'], ['city', 'Town or city'], ['postcode', 'Postcode'], ['opening_hours', 'Opening hours']];

export function EditDialog({ business: b, onClose, onSaved }: { business: Business; onClose: () => void; onSaved: () => void }) {
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const submit = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const f = Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>;
    // Only what changed is sent, so a field nobody touched is never recorded as confirmed by a person.
    const patch: Record<string, unknown> = {};
    for (const k of ['name', 'industry', 'state', ...TEXT.map((t) => t[0])]) if ((f[k] ?? '').trim() !== ((b as unknown as Record<string, string | null>)[k] ?? '')) patch[k] = f[k]!.trim() || null;
    const tags = f.tags!.split(',').map((t) => t.trim()).filter(Boolean);
    if (tags.join() !== b.tags.join()) patch.tags = tags;
    const socials = f.socials!.split(/\s+/).filter(Boolean);
    if (socials.join() !== b.socials.map((s) => s.url).join()) patch.socials = socials;
    if (f.website_status !== b.website_status) patch.website_status = f.website_status;
    if (!Object.keys(patch).length) return onClose();
    setBusy(true); setError('');
    try { await api(`/api/businesses/${b.id}`, { method: 'PATCH', body: patch }); onSaved(); onClose(); } catch (x) { setError(errorText(x)); setBusy(false); }
  };
  return (
    <Dialog open onClose={onClose} title="Edit business" size="lg" footer={<Button type="submit" form="edit-business" variant="primary" busy={busy}>Save changes</Button>}>
      <form id="edit-business" onSubmit={submit} className="grid gap-3 sm:grid-cols-2">
        {error && <div className="sm:col-span-2"><ErrorNote>{error}</ErrorNote></div>}
        <Field label="Name" className="sm:col-span-2">{(id) => <Input id={id} name="name" defaultValue={b.name} required maxLength={300} />}</Field>
        <Field label="Industry">{(id) => <Select id={id} name="industry" defaultValue={b.industry ?? ''}><option value="">Unknown</option>{INDUSTRIES.map((x) => <option key={x.id} value={x.id}>{x.label.en}</option>)}</Select>}</Field>
        <Field label="State">{(id) => <Select id={id} name="state" defaultValue={b.state ?? ''}><option value="">Unknown</option>{Object.entries(STATE_NAMES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</Select>}</Field>
        {TEXT.map(([k, label, hint]) => <Field key={k} label={label} hint={hint}>{(id) => <Input id={id} name={k} defaultValue={(b[k] as string | null) ?? ''} />}</Field>)}
        <Field label="Website status" hint="Choose Not found only after you have searched for it.">{(id) => <Select id={id} name="website_status" defaultValue={b.website_status}>{Object.entries(WEBSITE_STATUS).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}</Select>}</Field>
        <Field label="Social pages" className="sm:col-span-2" hint="Web addresses separated by spaces.">{(id) => <Input id={id} name="socials" defaultValue={b.socials.map((s) => s.url).join(' ')} />}</Field>
        <Field label="Tags" className="sm:col-span-2" hint="Separated by commas.">{(id) => <Input id={id} name="tags" defaultValue={b.tags.join(', ')} />}</Field>
        <p className="text-xs text-fg-3 sm:col-span-2">Only record information the business publishes itself. Do not add private numbers.</p>
      </form>
    </Dialog>
  );
}
