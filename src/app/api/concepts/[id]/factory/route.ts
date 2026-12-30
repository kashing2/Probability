import { route } from '@/server/api';
import { sendToFactory } from '@/server/concepts/factory';

export const POST = route({ permission: 'concepts.share', limit: 10 }, ({ scope, params }) => sendToFactory(scope, params.id!));
