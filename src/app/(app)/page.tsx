import { Overview } from '@/components/overview/overview';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Overview');
export default function Page() {
  return <Overview />;
}
