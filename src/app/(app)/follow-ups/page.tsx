import type { Metadata } from 'next';
import { Suspense } from 'react';
import { FollowUpsView } from '@/components/crm/follow-ups-view';

export const metadata: Metadata = { title: 'Follow-ups' };
export default function Page() {
  return <Suspense><FollowUpsView /></Suspense>;
}
