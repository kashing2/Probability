import type { Metadata } from 'next';
import { LeadProfile } from '@/components/profile/lead-profile';

export const metadata: Metadata = { title: 'Lead' };
export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  return <LeadProfile id={(await params).id} />;
}
