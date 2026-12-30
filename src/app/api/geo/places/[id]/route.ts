import { route } from '@/server/api';
import { placeOutline } from '@/server/map';

export const GET = route({ permission: 'data.read' }, ({ params }) => placeOutline(params.id!));
