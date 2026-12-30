import type { Metadata } from 'next';
import { Suspense } from 'react';
import { LeadsView } from '@/components/crm/leads-view';

export const metadata: Metadata = { title: 'Lead Database' };
export default function Page() {
  return <Suspense><LeadsView /></Suspense>;
}
