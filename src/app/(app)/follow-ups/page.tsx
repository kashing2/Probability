import { Suspense } from 'react';
import { FollowUpsView } from '@/components/crm/follow-ups-view';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Follow-ups');
export default function Page() {
  return <Suspense><FollowUpsView /></Suspense>;
}
