'use client';
import { useState, type FormEvent } from 'react';
import { api, errorText } from '@/lib/client';
import { Button, ErrorNote, Field, Input } from './ui';
import { useTr } from './i18n';

export interface AuthField { name: string; label: string; type?: string; autoComplete: string; hint?: string; value?: string; readOnly?: boolean }

export function AuthForm({ action, fields, submit, extra, next = '/' }: { action: string; fields: AuthField[]; submit: string; extra?: Record<string, string>; next?: string }) {
  const tr = useTr();
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const send = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    setBusy(true);
    setError('');
    try {
      await api(action, { body: { ...Object.fromEntries(new FormData(e.currentTarget)), ...extra } });
      location.assign(next);
    } catch (x) {
      setError(tr(errorText(x)));
      setBusy(false);
    }
  };
  return (
    <form onSubmit={send} className="flex flex-col gap-4">
      {fields.map((f) => (
        <Field key={f.name} label={tr(f.label)} hint={tr(f.hint)}>
          {(id) => <Input id={id} name={f.name} type={f.type ?? 'text'} autoComplete={f.autoComplete} defaultValue={f.value} readOnly={f.readOnly} required className="h-10" />}
        </Field>
      ))}
      {error && <ErrorNote>{error}</ErrorNote>}
      <Button type="submit" variant="primary" busy={busy} className="mt-1 h-10">{tr(submit)}</Button>
    </form>
  );
}
