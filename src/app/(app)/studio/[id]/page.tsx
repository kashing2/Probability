import type { Metadata } from 'next';
import { Editor } from '@/components/studio/editor';

export const metadata: Metadata = { title: 'Concept' };
export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Editor id={(await params).id} />;
}
