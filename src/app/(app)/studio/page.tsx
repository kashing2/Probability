import type { Metadata } from 'next';
import { Suspense } from 'react';
import { Gallery } from '@/components/studio/gallery';

export const metadata: Metadata = { title: 'Demo Studio' };
export default function Page() {
  return <Suspense><Gallery /></Suspense>;
}
