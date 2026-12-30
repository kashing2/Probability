import type { Metadata } from 'next';
import { Suspense } from 'react';
import { PortfolioView } from '@/components/crm/portfolio-view';

export const metadata: Metadata = { title: 'Portfolio' };
export default function Page() {
  return <Suspense><PortfolioView /></Suspense>;
}
