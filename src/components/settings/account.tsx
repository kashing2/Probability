'use client';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { useViewer } from '../shell';
import { Button, Field, Input, useToast } from '../ui';
import { Section } from './settings';

export function AccountTab() {
  const viewer = useViewer();
  const router = useRouter();
  const toast = useToast();
  const [name, setName] = useState(viewer.name);
  const [current, setCurrent] = useState('');
  const [password, setPassword] = useState('');
  const send = async (body: object, done: string) => {
    try { await api('/api/account', { method: 'PATCH', body }); toast(done); return true; } catch (e) { toast(errorText(e), { tone: 'error' }); return false; }
  };
  return (
    <>
      <Section title="Your name">
        <form className="flex max-w-md items-end gap-2" onSubmit={async (e) => { e.preventDefault(); if (await send({ name }, 'Name saved.')) router.refresh(); }}>
          <Field label="Name" className="flex-1">{(id) => <Input id={id} autoComplete="name" maxLength={80} value={name} onChange={(e) => setName(e.target.value)} />}</Field>
          <Button type="submit" disabled={!name.trim() || name === viewer.name}>Save</Button>
        </form>
      </Section>
      <Section title="Password" text="Changing it signs you out everywhere else.">
        <form className="grid max-w-md gap-4" onSubmit={async (e) => { e.preventDefault(); if (await send({ current, password }, 'Password changed.')) { setCurrent(''); setPassword(''); } }}>
          <Field label="Current password">{(id) => <Input id={id} type="password" autoComplete="current-password" value={current} onChange={(e) => setCurrent(e.target.value)} />}</Field>
          <Field label="New password" hint="At least 10 characters">{(id) => <Input id={id} type="password" autoComplete="new-password" minLength={10} value={password} onChange={(e) => setPassword(e.target.value)} />}</Field>
          <div><Button type="submit" disabled={!current || password.length < 10}>Change password</Button></div>
        </form>
      </Section>
    </>
  );
}
