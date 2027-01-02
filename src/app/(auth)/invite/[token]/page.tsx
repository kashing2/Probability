import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { readInvite } from '@/server/accounts';
import { getTr, pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Join workspace');

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const tr = await getTr();
  const { token } = await params;
  const invite = await readInvite(token);
  if (!invite)
    return (
      <AuthFrame title={tr('This invitation has expired')} note={tr('It may also have been used already. Ask for a new link.')}>
        <Link href="/login" className="text-sm text-violet-soft hover:underline">{tr('Go to sign in')}</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title={tr('Join {0}', invite.orgName)} note={tr('You will join as {0}.', invite.role)}>
      <AuthForm action="/api/auth/invite" submit={tr('Join workspace')} extra={{ token }} fields={[
        { name: 'email', label: tr('Email'), type: 'email', autoComplete: 'email', value: invite.email, readOnly: true },
        { name: 'name', label: tr('Your name'), autoComplete: 'name' },
        { name: 'password', label: tr('Password'), type: 'password', autoComplete: 'new-password', hint: tr('At least 10 characters. If you already have an account, enter its password.') }
      ]} />
    </AuthFrame>
  );
}
