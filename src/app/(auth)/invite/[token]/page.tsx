import type { Metadata } from 'next';
import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { readInvite } from '@/server/accounts';

export const metadata: Metadata = { title: 'Join workspace' };

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const invite = await readInvite(token);
  if (!invite)
    return (
      <AuthFrame title="This invitation has expired" note="It may also have been used already. Ask for a new link.">
        <Link href="/login" className="text-sm text-violet-soft hover:underline">Go to sign in</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title={`Join ${invite.orgName}`} note={`You will join as ${invite.role}.`}>
      <AuthForm action="/api/auth/invite" submit="Join workspace" extra={{ token }} fields={[
        { name: 'email', label: 'Email', type: 'email', autoComplete: 'email', value: invite.email, readOnly: true },
        { name: 'name', label: 'Your name', autoComplete: 'name' },
        { name: 'password', label: 'Password', type: 'password', autoComplete: 'new-password', hint: 'At least 10 characters. If you already have an account, enter its password.' }
      ]} />
    </AuthFrame>
  );
}
