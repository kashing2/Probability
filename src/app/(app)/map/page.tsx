import { Suspense } from 'react';
import { MapWorkspace } from '@/components/map/workspace';
import { env } from '@/server/env';
import { mapData } from '@/server/map';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Business Map');

export default async function MapPage() {
  return (
    <Suspense>
      <MapWorkspace styleUrl={env.mapStyleUrl ?? null} data={await mapData()} />
    </Suspense>
  );
}
