import type { Metadata } from 'next';
import { Suspense } from 'react';
import { MapWorkspace } from '@/components/map/workspace';
import { env } from '@/server/env';
import { mapData } from '@/server/map';

export const metadata: Metadata = { title: 'Business Map' };

export default async function MapPage() {
  return (
    <Suspense>
      <MapWorkspace styleUrl={env.mapStyleUrl ?? null} data={await mapData()} />
    </Suspense>
  );
}
