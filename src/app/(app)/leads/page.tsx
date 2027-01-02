import { Suspense } from 'react';
import { LeadsView } from '@/components/crm/leads-view';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Lead Database');
export default function Page() {
  return <Suspense><LeadsView /></Suspense>;
}
