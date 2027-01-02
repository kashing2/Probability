'use client';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, Field, Input, useToast } from '../ui';
import { Section } from './settings';
import { LanguageSwitch, useTr } from '../i18n';

export function AccountTab() {
  const tr = useTr();
  const viewer = useViewer();
  const router = useRouter();
  const toast = useToast();
  const [name, setName] = useState(viewer.name);
  const [current, setCurrent] = useState('');
  const [password, setPassword] = useState('');
  const send = async (body: object, done: string) => {
    try { await api('/api/account', { method: 'PATCH', body }); toast(done); return true; } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); return false; }
  };
  return (
    <>
      <Section title={tr('Language')} text={tr('The interface only. Messages and concepts have their own language setting.')}>
        <LanguageSwitch className="w-60" />
      </Section>
      <Section title={tr('Your name')}>
        <form className="flex max-w-md items-end gap-2" onSubmit={async (e) => { e.preventDefault(); if (await send({ name }, tr('Name saved.'))) router.refresh(); }}>
          <Field label={tr('Name')} className="flex-1">{(id) => <Input id={id} autoComplete="name" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />}</Field>
          <Button type="submit" disabled={!name.trim() || name === viewer.name}>{tr('Save')}</Button>
        </form>
      </Section>
      <Section title={tr('Password')} text={tr('Changing it signs you out everywhere else.')}>
        <form className="grid max-w-md gap-4" onSubmit={async (e) => { e.preventDefault(); if (await send({ current, password }, tr('Password changed.'))) { setCurrent(''); setPassword(''); } }}>
          <Field label={tr('Current password')}>{(id) => <Input id={id} type="password" autoComplete="current-password" value={current} onChange={(e) => setCurrent(e.target.value)} />}</Field>
          <Field label={tr('New password')} hint={tr('At least 10 characters')}>{(id) => <Input id={id} type="password" autoComplete="new-password" minLength={10} value={password} onChange={(e) => setPassword(e.target.value)} />}</Field>
          <div><Button type="submit" disabled={!current || password.length < 10}>{tr('Change password')}</Button></div>
        </form>
      </Section>
    </>
  );
}
