import { Suspense } from 'react';
import { PortfolioView } from '@/components/crm/portfolio-view';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Portfolio');
export default function Page() {
  return <Suspense><PortfolioView /></Suspense>;
}
