import { Suspense } from 'react';
import { Discover } from '@/components/discover/discover';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Discover');
export default function Page() {
  return <Suspense><Discover /></Suspense>;
}
