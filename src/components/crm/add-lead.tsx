'use client';
import { FileSpreadsheet, PencilLine } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { STATE_NAMES } from '@/lib/format';
import { cleanEmail, cleanUrl, parsePhone, socialNetwork } from '@/lib/normalize';
import { INDUSTRIES } from '@/lib/taxonomy';
import { Button, Dialog, ErrorNote, Field, Input, Select, useToast } from '../ui';
import { useRefresh } from './hooks';
import { TagInput } from './pickers';

export function AddChooser({ onClose, onOne, onImport, canImport }: { onClose: () => void; onOne: () => void; onImport: () => void; canImport: boolean }) {
  const card = 'flex w-full items-start gap-3 rounded-lg border border-line-strong bg-slate p-3.5 text-left transition-colors hover:border-[#4a4a55] hover:bg-steel [&_svg]:mt-0.5 [&_svg]:size-4.5 [&_svg]:shrink-0 [&_svg]:text-violet-soft';
  return (
    <Dialog open onClose={onClose} title="Add leads">
      <div className="flex flex-col gap-2.5">
        <button type="button" onClick={onOne} className={card}><PencilLine aria-hidden /><span><span className="block text-sm font-medium">Enter one business</span><span className="mt-0.5 block text-xs text-fg-3">Type its name and whatever public details you have.</span></span></button>
        {canImport && <button type="button" onClick={onImport} className={card}><FileSpreadsheet aria-hidden /><span><span className="block text-sm font-medium">Import a spreadsheet</span><span className="mt-0.5 block text-xs text-fg-3">CSV or Excel, up to 5,000 rows. You check every column before anything is saved.</span></span></button>}
      </div>
    </Dialog>
  );
}

const EMPTY = { name: '', industry: '', phone: '', email: '', website_url: '', whatsapp_url: '', address: '', postcode: '', city: '', state: '' };

export function AddLeadDialog({ onClose, onDuplicates }: { onClose: () => void; onDuplicates: () => void }) {
  const [f, setF] = useState(EMPTY);
  const [social, setSocial] = useState('');
  const [tags, setTags] = useState<string[]>([]);
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const refresh = useRefresh();
  const toast = useToast();
  const router = useRouter();
  const [checked, setChecked] = useState(false);
  // The server silently leaves out unusable contact details from bulk sources. A person typing one in should hear about it.
  const wa = f.whatsapp_url.trim();
  const waNumber = parsePhone(wa);
  const problems: Partial<Record<keyof typeof EMPTY | 'social', string>> = {
    ...(f.phone.trim() && !parsePhone(f.phone) && { phone: 'Not a valid phone number.' }),
    ...(f.email.trim() && !cleanEmail(f.email) && { email: 'Not a valid email address.' }),
    ...(f.website_url.trim() && !cleanUrl(f.website_url) && { website_url: 'Not a public web address.' }),
    ...(wa && !waNumber && !/^(https?:\/\/)?(wa\.me|(api\.|www\.)?whatsapp\.com|wasap\.my)\//i.test(wa) && { whatsapp_url: 'Enter a phone number or a wa.me link.' }),
    ...(social.trim() && !socialNetwork(cleanUrl(social) ?? '') && { social: 'Not a link to a social profile.' })
  };
  const field = (k: keyof typeof EMPTY, label: string, p: { type?: string; placeholder?: string; hint?: string; className?: string; autoFocus?: boolean; inputMode?: 'tel' | 'url' | 'email' | 'numeric' } = {}) => (
    <Field label={label} hint={p.hint} error={checked ? problems[k] : null} className={p.className}>{(id) => <Input id={id} autoFocus={p.autoFocus} inputMode={p.inputMode} placeholder={p.placeholder} value={f[k]} onChange={(e) => setF({ ...f, [k]: e.target.value })} />}</Field>
  );
  const save = async () => {
    setChecked(true);
    if (Object.keys(problems).length) return;
    set({ busy: true });
    try {
      const r = await api<{ id: string; status: 'created' | 'matched'; duplicates: { name: string; branch: boolean }[] }>('/api/businesses', {
        body: { ...f, whatsapp_url: waNumber && !wa.includes('/') ? `https://wa.me/${waNumber.e164.slice(1)}` : wa, socials: social.trim() ? [social.trim()] : undefined, tags }
      });
      const open = { label: 'Open', run: () => router.push(`/leads/${r.id}`) };
      const twin = r.duplicates.find((d) => !d.branch);
      if (r.status === 'matched') toast('This business was already in your list. New details were added to it.', { action: open });
      else if (twin) toast(`Added. It looks similar to ${twin.name}.`, { action: { label: 'Compare', run: onDuplicates } });
      else toast(`${f.name.trim()} added.`, { action: open });
      void refresh(r.id);
      onClose();
    } catch (e) {
      set({ error: errorText(e) });
    }
  };
  return (
    <Dialog open onClose={onClose} title="Add a lead" footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={state.busy} disabled={!f.name.trim()} onClick={save}>Add lead</Button></>}>
      <form className="grid gap-3 sm:grid-cols-2" onSubmit={(e) => { e.preventDefault(); if (f.name.trim()) void save(); }}>
        {field('name', 'Business name', { className: 'sm:col-span-2', autoFocus: true })}
        <Field label="Industry">{(id) => <Select id={id} value={f.industry} onChange={(e) => setF({ ...f, industry: e.target.value })}><option value="">Not set</option>{INDUSTRIES.map((i) => <option key={i.id} value={i.id}>{i.label.en}</option>)}</Select>}</Field>
        {field('website_url', 'Website', { placeholder: 'example.com.my', inputMode: 'url' })}
        {field('phone', 'Phone', { placeholder: '05-254 1111', inputMode: 'tel' })}
        {field('whatsapp_url', 'WhatsApp', { placeholder: '012-345 6789 or wa.me link', inputMode: 'tel' })}
        {field('email', 'Email', { inputMode: 'email' })}
        <Field label="Facebook or Instagram link" error={checked ? problems.social : null}>{(id) => <Input id={id} value={social} inputMode="url" onChange={(e) => setSocial(e.target.value)} />}</Field>
        {field('address', 'Address', { className: 'sm:col-span-2' })}
        {field('city', 'City or town')}
        <div className="grid grid-cols-[1fr_6rem] gap-3">
          <Field label="State">{(id) => <Select id={id} value={f.state} onChange={(e) => setF({ ...f, state: e.target.value })}><option value="">Not set</option>{Object.entries(STATE_NAMES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</Select>}</Field>
          {field('postcode', 'Postcode', { inputMode: 'numeric' })}
        </div>
        <Field label="Tags" className="sm:col-span-2">{(id) => <TagInput id={id} value={tags} onChange={setTags} />}</Field>
        <button type="submit" hidden />
      </form>
      <p className="mt-3 text-xs text-fg-3">Use details the business has published itself. If it is already in your list, this adds to that record.</p>
      {state.error && <div className="mt-3"><ErrorNote>{state.error}</ErrorNote></div>}
    </Dialog>
  );
}
