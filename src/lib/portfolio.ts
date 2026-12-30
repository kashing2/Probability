import { industryById, type ServiceId } from './taxonomy';
import { SERVICE_LABEL } from './catalogue';

export const PERMISSIONS = {
  own_project: { label: 'Our own project', color: '#3fb27f', help: 'KODE Studio or its founder owns this project.' },
  granted: { label: 'Client agreed', color: '#3fb27f', help: 'The client has agreed that you may show it.' },
  unconfirmed: { label: 'Permission not confirmed', color: '#e0a13c', help: 'Ask the client before you show this to prospects.' },
  declined: { label: 'Client declined', color: '#c65b5b', help: 'Never offered in outreach.' }
} as const;
export type PortfolioPermission = keyof typeof PERMISSIONS;

export interface PortfolioProject {
  id: string;
  name: string;
  url: string | null;
  industries: string[];
  services: string[];
  technology: string[];
  description: string;
  case_study: string | null;
  case_study_approved: boolean;
  verified_results: string | null;
  permission: PortfolioPermission;
  position: number;
  files?: { id: string; label: string | null; name: string; width: number | null; height: number | null }[];
}
export interface PortfolioMatch<P> {
  project: P;
  /** Why this project is relevant, in words that can be shown. */
  reason: string;
  score: number;
  /** True until somebody confirms that the client agreed. The project must not go to a prospect before then. */
  needs_permission: boolean;
}

const list = (x: string[]) => (x.length < 2 ? (x[0] ?? '') : `${x.slice(0, -1).join(', ')} and ${x.at(-1)}`);

/** Projects worth mentioning to a business, best first. Projects whose client declined are never returned. */
export function matchPortfolio<P extends Pick<PortfolioProject, 'industries' | 'services' | 'permission' | 'position'>>(projects: P[], industry: string | null | undefined, services: string[] = []): PortfolioMatch<P>[] {
  return projects
    .filter((p) => p.permission !== 'declined')
    .map((project) => {
      const same = !!industry && project.industries.includes(industry);
      const shared = services.filter((s) => project.services.includes(s));
      const why = [
        same && `Made for the same trade (${industryById.get(industry!)?.label.en.toLowerCase() ?? industry})`,
        shared.length && `${same ? 'shows' : 'Shows'} the ${list(shared.map((s) => SERVICE_LABEL[s as ServiceId]?.en.toLowerCase() ?? s))} work this business may need`
      ].filter(Boolean);
      return { project, reason: why.length ? `${why.join(' and ')}.` : '', score: (same ? 3 : 0) + shared.length, needs_permission: project.permission === 'unconfirmed' };
    })
    .filter((m) => m.score > 0)
    .sort((a, b) => b.score - a.score || Number(a.needs_permission) - Number(b.needs_permission) || a.project.position - b.project.position);
}
