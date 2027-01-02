import { Editor } from '@/components/studio/editor';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Concept');
export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Editor id={(await params).id} />;
}
