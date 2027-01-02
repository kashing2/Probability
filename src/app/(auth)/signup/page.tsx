import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { signupOpen } from '@/server/auth';
import { getTr, pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Create workspace');
export const dynamic = 'force-dynamic';

export default async function Page() {
  const tr = await getTr();
  if (!(await signupOpen()))
    return (
      <AuthFrame title={tr('Sign-up is closed')} note={tr('Ask an administrator of your workspace for an invitation link.')}>
        <Link href="/login" className="text-sm text-violet-soft hover:underline">{tr('Go to sign in')}</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title={tr('Create your workspace')} note={<>{tr('Already have one?')}{' '}<Link href="/login" className="text-violet-soft hover:underline">{tr('Sign in')}</Link></>}>
      <AuthForm action="/api/auth/signup" submit={tr('Create workspace')} fields={[
        { name: 'organisation', label: tr('Company name'), autoComplete: 'organization' },
        { name: 'name', label: tr('Your name'), autoComplete: 'name' },
        { name: 'email', label: tr('Email'), type: 'email', autoComplete: 'email' },
        { name: 'password', label: tr('Password'), type: 'password', autoComplete: 'new-password', hint: tr('At least 10 characters.') }
      ]} />
    </AuthFrame>
  );
}
