export const ROLES = ['owner', 'admin', 'manager', 'sales', 'viewer'] as const;
export type Role = (typeof ROLES)[number];

/** What each permission allows. A role holds every permission listed for it. */
const GRANTS = {
  'data.read': ['owner', 'admin', 'manager', 'sales', 'viewer'],
  'leads.write': ['owner', 'admin', 'manager', 'sales'],
  'leads.delete': ['owner', 'admin', 'manager'],
  'leads.import': ['owner', 'admin', 'manager', 'sales'],
  'leads.export': ['owner', 'admin', 'manager'],
  'messages.approve': ['owner', 'admin', 'manager', 'sales'],
  'concepts.share': ['owner', 'admin', 'manager', 'sales'],
  'portfolio.write': ['owner', 'admin', 'manager'],
  'automation.write': ['owner', 'admin', 'manager'],
  'settings.write': ['owner', 'admin'],
  'team.write': ['owner', 'admin'],
  'audit.read': ['owner', 'admin']
} as const satisfies Record<string, readonly Role[]>;

export type Permission = keyof typeof GRANTS;
export const can = (role: Role, p: Permission) => (GRANTS[p] as readonly Role[]).includes(role);
