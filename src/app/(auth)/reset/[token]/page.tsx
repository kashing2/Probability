import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { readReset } from '@/server/accounts';
import { getTr, pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Choose a new password');

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const tr = await getTr();
  const { token } = await params;
  const reset = await readReset(token);
  if (!reset)
    return (
      <AuthFrame title={tr('This link has expired')} note={tr('It may also have been used already. Ask for a new one.')}>
        <Link href="/login" className="text-sm text-violet-soft hover:underline">{tr('Go to sign in')}</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title={tr('Choose a new password')} note={tr('You will be signed out everywhere, then sign in with the new password.')}>
      <AuthForm action="/api/auth/reset" submit={tr('Save password')} next="/login" extra={{ token }} fields={[
        { name: 'email', label: tr('Email'), type: 'email', autoComplete: 'username', value: reset.email, readOnly: true },
        { name: 'password', label: tr('New password'), type: 'password', autoComplete: 'new-password', hint: tr('At least 10 characters.') }
      ]} />
    </AuthFrame>
  );
}
