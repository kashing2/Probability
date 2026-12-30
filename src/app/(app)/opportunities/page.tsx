import type { Metadata } from 'next';
import { Suspense } from 'react';
import { Opportunities } from '@/components/overview/opportunities';

export const metadata: Metadata = { title: 'Opportunities' };
export default function Page() {
  return <Suspense><Opportunities /></Suspense>;
}
