import { route } from '@/server/api';
import { queueConceptJob } from '@/server/concepts/service';

export const POST = route({ permission: 'leads.write', limit: 20 }, ({ scope, params }) => queueConceptJob(scope, params.id!, 'concept_screenshots'));
