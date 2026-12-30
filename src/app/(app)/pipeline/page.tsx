import type { Metadata } from 'next';
import { Suspense } from 'react';
import { PipelineView } from '@/components/crm/board';

export const metadata: Metadata = { title: 'Sales Pipeline' };
export default function Page() {
  return <Suspense><PipelineView /></Suspense>;
}
