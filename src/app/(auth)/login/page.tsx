import Link from 'next/link';
import { redirect } from 'next/navigation';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { getSession, signupOpen } from '@/server/auth';
import { getTr, pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Sign in');

export default async function Page({ searchParams }: { searchParams: Promise<{ next?: string }> }) {
  const tr = await getTr();
  if (await getSession()) redirect('/');
  const { next } = await searchParams;
  const open = await signupOpen();
  // Only paths on this site, so the link cannot be used to send people elsewhere after signing in.
  const safe = next && /^\/(?![/\\])/.test(next) ? next : '/';
  return (
    <AuthFrame title={tr('Sign in')} note={open ? <>{tr('New here?')}{' '}<Link href="/signup" className="text-violet-soft hover:underline">{tr('Create your workspace')}</Link></> : tr('New team members join by invitation.')}>
      <AuthForm action="/api/auth/login" submit={tr('Sign in')} next={safe} fields={[
        { name: 'email', label: tr('Email'), type: 'email', autoComplete: 'email' },
        { name: 'password', label: tr('Password'), type: 'password', autoComplete: 'current-password' }
      ]} />
    </AuthFrame>
  );
}
