import type { Metadata } from 'next';
import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { readReset } from '@/server/accounts';

export const metadata: Metadata = { title: 'Choose a new password' };

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const reset = await readReset(token);
  if (!reset)
    return (
      <AuthFrame title="This link has expired" note="It may also have been used already. Ask for a new one.">
        <Link href="/login" className="text-sm text-violet-soft hover:underline">Go to sign in</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title="Choose a new password" note="You will be signed out everywhere, then sign in with the new password.">
      <AuthForm action="/api/auth/reset" submit="Save password" next="/login" extra={{ token }} fields={[
        { name: 'email', label: 'Email', type: 'email', autoComplete: 'username', value: reset.email, readOnly: true },
        { name: 'password', label: 'New password', type: 'password', autoComplete: 'new-password', hint: 'At least 10 characters.' }
      ]} />
    </AuthFrame>
  );
}
