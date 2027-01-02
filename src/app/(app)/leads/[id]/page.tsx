import { LeadProfile } from '@/components/profile/lead-profile';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Lead');
export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  return <LeadProfile id={(await params).id} />;
}
