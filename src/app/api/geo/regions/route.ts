import { route } from '@/server/api';
import { listRegions } from '@/server/map';

export const GET = route({ permission: 'data.read' }, async () => ({ items: await listRegions() }));
