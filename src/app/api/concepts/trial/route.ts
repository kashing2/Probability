import { route } from '@/server/api';
import { trialQuery } from '@/server/concepts/bodies';
import { htmlResponse } from '@/server/concepts/page';
import { trialPage } from '@/server/concepts/service';

/** Draws a direction for a business without saving anything, for the "New concept" chooser. */
export const GET = route({ permission: 'data.read', query: trialQuery }, async ({ scope, query }) => htmlResponse(await trialPage(scope, query.business, query.direction, query.language), { ancestors: "'self'" }));
