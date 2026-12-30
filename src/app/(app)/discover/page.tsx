import type { Metadata } from 'next';
import { Suspense } from 'react';
import { Discover } from '@/components/discover/discover';

export const metadata: Metadata = { title: 'Discover' };
export default function Page() {
  return <Suspense><Discover /></Suspense>;
}
