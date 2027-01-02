import { Suspense } from 'react';
import { SettingsView } from '@/components/settings/settings';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Settings');
export default function Page() {
  return <Suspense><SettingsView /></Suspense>;
}
