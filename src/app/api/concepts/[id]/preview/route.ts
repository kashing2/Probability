import { route } from '@/server/api';
import { htmlResponse } from '@/server/concepts/page';
import { loadPage } from '@/server/concepts/service';

export const GET = route({ permission: 'data.read', limit: 1200 }, async ({ scope, params }) => htmlResponse((await loadPage(scope, params.id!, 'preview')).html, { ancestors: "'self'" }));
