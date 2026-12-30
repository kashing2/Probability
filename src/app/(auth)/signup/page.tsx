import type { Metadata } from 'next';
import Link from 'next/link';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { signupOpen } from '@/server/auth';

export const metadata: Metadata = { title: 'Create workspace' };
export const dynamic = 'force-dynamic';

export default async function Page() {
  if (!(await signupOpen()))
    return (
      <AuthFrame title="Sign-up is closed" note="Ask an administrator of your workspace for an invitation link.">
        <Link href="/login" className="text-sm text-violet-soft hover:underline">Go to sign in</Link>
      </AuthFrame>
    );
  return (
    <AuthFrame title="Create your workspace" note={<>Already have one? <Link href="/login" className="text-violet-soft hover:underline">Sign in</Link></>}>
      <AuthForm action="/api/auth/signup" submit="Create workspace" fields={[
        { name: 'organisation', label: 'Company name', autoComplete: 'organization' },
        { name: 'name', label: 'Your name', autoComplete: 'name' },
        { name: 'email', label: 'Email', type: 'email', autoComplete: 'email' },
        { name: 'password', label: 'Password', type: 'password', autoComplete: 'new-password', hint: 'At least 10 characters.' }
      ]} />
    </AuthFrame>
  );
}
