import { Suspense } from 'react';
import { Gallery } from '@/components/studio/gallery';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Demo Studio');
export default function Page() {
  return <Suspense><Gallery /></Suspense>;
}
