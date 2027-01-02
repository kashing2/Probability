import { Suspense } from 'react';
import { PipelineView } from '@/components/crm/board';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Sales Pipeline');
export default function Page() {
  return <Suspense><PipelineView /></Suspense>;
}
