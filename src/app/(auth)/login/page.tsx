import type { Metadata } from 'next';
import Link from 'next/link';
import { redirect } from 'next/navigation';
import { AuthForm } from '@/components/auth-form';
import { AuthFrame } from '@/components/auth-frame';
import { getSession, signupOpen } from '@/server/auth';

export const metadata: Metadata = { title: 'Sign in' };

export default async function Page({ searchParams }: { searchParams: Promise<{ next?: string }> }) {
  if (await getSession()) redirect('/');
  const { next } = await searchParams;
  const open = await signupOpen();
  // Only paths on this site, so the link cannot be used to send people elsewhere after signing in.
  const safe = next && /^\/(?![/\\])/.test(next) ? next : '/';
  return (
    <AuthFrame title="Sign in" note={open ? <>New here? <Link href="/signup" className="text-violet-soft hover:underline">Create your workspace</Link></> : 'New team members join by invitation.'}>
      <AuthForm action="/api/auth/login" submit="Sign in" next={safe} fields={[
        { name: 'email', label: 'Email', type: 'email', autoComplete: 'email' },
        { name: 'password', label: 'Password', type: 'password', autoComplete: 'current-password' }
      ]} />
    </AuthFrame>
  );
}
