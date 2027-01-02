import { Suspense } from 'react';
import { Opportunities } from '@/components/overview/opportunities';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Opportunities');
export default function Page() {
  return <Suspense><Opportunities /></Suspense>;
}
