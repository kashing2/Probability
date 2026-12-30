import { BarChart3, Bot, Briefcase, CalendarClock, Compass, Gauge, KanbanSquare, LayoutDashboard, MapPinned, MonitorSmartphone, Settings, Table2, Target, type LucideIcon } from 'lucide-react';

export interface NavItem { href: string; label: string; icon: LucideIcon; hint: string }
/** Core navigation, grouped the way a day of selling runs: find, understand, sell, improve. */
export const NAV: NavItem[][] = [
  [
    { href: '/', label: 'Overview', icon: LayoutDashboard, hint: 'What needs attention today' },
    { href: '/discover', label: 'Discover', icon: Compass, hint: 'Search businesses in plain language' },
    { href: '/map', label: 'Business Map', icon: MapPinned, hint: 'Explore by area' }
  ],
  [
    { href: '/leads', label: 'Lead Database', icon: Table2, hint: 'Every saved business' },
    { href: '/analysis', label: 'Website Analysis', icon: Gauge, hint: 'Test public websites' },
    { href: '/opportunities', label: 'Opportunities', icon: Target, hint: 'Ranked by evidence' },
    { href: '/studio', label: 'Demo Studio', icon: MonitorSmartphone, hint: 'Website concepts' }
  ],
  [
    { href: '/pipeline', label: 'Sales Pipeline', icon: KanbanSquare, hint: 'Move leads to a decision' },
    { href: '/follow-ups', label: 'Follow-ups', icon: CalendarClock, hint: 'Calendar and reminders' },
    { href: '/portfolio', label: 'Portfolio', icon: Briefcase, hint: 'Projects to show' }
  ],
  [
    { href: '/analytics', label: 'Analytics', icon: BarChart3, hint: 'Funnel and revenue' },
    { href: '/automation', label: 'Automation', icon: Bot, hint: 'Scheduled discovery' },
    { href: '/settings', label: 'Settings', icon: Settings, hint: 'Scoring, team, data' }
  ]
];
export const NAV_FLAT = NAV.flat();
