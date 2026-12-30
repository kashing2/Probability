import { redirect } from 'next/navigation';
import { Shell } from '@/components/shell';
import { getSession } from '@/server/auth';

export const dynamic = 'force-dynamic';

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const s = await getSession();
  if (!s) redirect('/login');
  return (
    <Shell viewer={{ userId: s.userId, name: s.name, email: s.email, role: s.role, org: { id: s.org.id, name: s.org.name, currency: s.org.currency, timezone: s.org.timezone } }}>
      {children}
    </Shell>
  );
}
