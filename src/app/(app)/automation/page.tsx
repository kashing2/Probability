import { Automation } from '@/components/automation/automation';
import { pageTitle } from '@/server/locale';

export const generateMetadata = () => pageTitle('Automation');
export default function Page() {
  return <Automation />;
}
