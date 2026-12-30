import { route } from '@/server/api';
import { providerList } from '@/server/discovery';

export const GET = route({ permission: 'data.read' }, async () => ({ items: await providerList() }));
