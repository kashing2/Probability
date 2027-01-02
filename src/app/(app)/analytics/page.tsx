import { Suspense } from 'react';
import { AnalyticsView } from '@/components/analytics/view';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Analytics');
export default function Page() {
  return <Suspense><AnalyticsView /></Suspense>;
}
