'use client';
import { Menu as MenuIcon, Search } from 'lucide-react';
import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { api } from '@/lib/client';
import { can as roleCan, type Permission, type Role } from '@/lib/permissions';
import { Wordmark } from './brand';
import { CommandPalette } from './command-palette';
import { NAV, NAV_FLAT } from './nav';
import { cx, Dialog, Menu, MenuItem, ToastProvider } from './ui';
import { LanguageSwitch, useTr } from './i18n';

export interface Viewer {
  userId: string;
  name: string;
  email: string;
  role: Role;
  org: { id: string; name: string; currency: string; timezone: string };
}
const ViewerContext = createContext<Viewer | null>(null);
/** The signed-in person. `can` mirrors the server's permission check so the interface hides what would be refused. */
export function useViewer() {
  const v = useContext(ViewerContext);
  if (!v) throw new Error('useViewer must be used inside the app shell');
  return { ...v, can: (p: Permission) => roleCan(v.role, p) };
}

const isActive = (path: string, href: string) => (href === '/' ? path === '/' : path === href || path.startsWith(`${href}/`));

function NavList({ onNavigate }: { onNavigate?: () => void }) {
  const tr = useTr();
  const path = usePathname();
  return (
    <nav aria-label={tr('Main')} className="flex flex-col gap-4">
      {NAV.map((group, g) => (
        <ul key={g} className="flex flex-col gap-px">
          {group.map(({ href, label, icon: Icon }) => {
            const on = isActive(path, href);
            return (
              <li key={href}>
                <Link href={href} onClick={onNavigate} aria-current={on ? 'page' : undefined}
                  className={cx('flex h-8 items-center gap-2.5 rounded-md px-2.5 text-sm transition-colors max-md:h-11', on ? 'bg-steel text-fg' : 'text-fg-3 hover:bg-slate hover:text-fg')}>
                  <Icon className={cx('size-4', on && 'text-violet-hi')} aria-hidden />
                  {tr(label)}
                </Link>
              </li>
            );
          })}
        </ul>
      ))}
    </nav>
  );
}

const MOBILE = ['/', '/discover', '/leads', '/pipeline'];

export function Shell({ viewer, children }: { viewer: Viewer; children: ReactNode }) {
  const tr = useTr();
  const path = usePathname();
  const router = useRouter();
  const [palette, setPalette] = useState(false);
  const [more, setMore] = useState(false);
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setPalette((o) => !o);
      }
    };
    document.addEventListener('keydown', key);
    return () => document.removeEventListener('keydown', key);
  }, []);
  const signOut = async () => {
    await api('/api/auth/logout', { method: 'POST' });
    router.replace('/login');
    router.refresh();
  };
  const account = (<Menu align="start" trigger={
      <span className="flex h-10 w-full items-center gap-2.5 rounded-md px-2 text-left hover:bg-slate">
        <span className="flex size-6 items-center justify-center rounded-full bg-violet-tint text-2xs font-semibold text-violet-soft" aria-hidden>{viewer.name.slice(0, 1).toUpperCase()}</span>
        <span className="min-w-0 leading-4">
          <span className="block truncate text-xs text-fg">{viewer.org.name}</span>
          <span className="block truncate text-2xs text-fg-3">{viewer.name}<span className="sr-only">{tr(', account menu')}</span></span>
        </span>
      </span>
    }>
      {(close) => (
        <>
          <MenuItem onClick={() => { close(); router.push('/settings'); }}>{tr('Settings')}</MenuItem>
          <MenuItem onClick={signOut}>{tr('Sign out')}</MenuItem>
        </>
      )}
    </Menu>);
  const full = path.startsWith('/map');
  return (
    <ViewerContext.Provider value={viewer}>
      <ToastProvider>
        <a href="#main" className="sr-only focus:not-sr-only focus:fixed focus:left-3 focus:top-3 focus:z-50 focus:rounded focus:bg-violet focus:px-3 focus:py-2">{tr('Skip to content')}</a>
        <div className="flex min-h-dvh">
          <aside className="sticky top-0 hidden h-dvh w-56 shrink-0 flex-col border-r border-line bg-coal px-2.5 pb-2 pt-4 md:flex">
            <Link href="/" className="px-2.5 pb-4"><Wordmark /></Link>
            <button type="button" onClick={() => setPalette(true)} className="mb-4 flex h-8 items-center gap-2 rounded-md border border-line-strong bg-graphite px-2.5 text-xs text-fg-3 transition-colors hover:text-fg">
              <Search className="size-3.5" aria-hidden />{' '}{tr('Search or jump to')}
              <kbd className="ml-auto font-sans text-2xs">Ctrl K</kbd>
            </button>
            <div className="min-h-0 flex-1 overflow-y-auto"><NavList /></div>
            <LanguageSwitch className="mx-2 mb-2 w-[calc(100%-1rem)]" />
            <div className="[&>div>button]:w-full [&_[role=menu]]:bottom-full [&_[role=menu]]:top-auto [&_[role=menu]]:mb-1">{account}</div>
          </aside>
          <div className="flex min-w-0 flex-1 flex-col">
            <header className="sticky top-0 z-30 flex h-13 items-center justify-between border-b border-line bg-ink/95 px-4 md:hidden">
              <Link href="/"><Wordmark /></Link>
              <button type="button" aria-label={tr('Search')} onClick={() => setPalette(true)} className="flex size-11 items-center justify-center text-fg-2"><Search className="size-5" /></button>
            </header>
            <main id="main" className={cx('min-w-0 flex-1', full ? '' : 'mx-auto w-full max-w-[1440px] px-4 pb-24 pt-5 md:px-7 md:pb-12 md:pt-6')}>{children}</main>
          </div>
        </div>
        <nav aria-label={tr('Quick')} className="fixed inset-x-0 bottom-0 z-30 grid grid-cols-5 border-t border-line bg-coal pb-[env(safe-area-inset-bottom)] md:hidden">
          {NAV_FLAT.filter((n) => MOBILE.includes(n.href)).map(({ href, label, icon: Icon }) => (
            <Link key={href} href={href} aria-current={isActive(path, href) ? 'page' : undefined} className={cx('flex h-14 flex-col items-center justify-center gap-1 text-2xs', isActive(path, href) ? 'text-fg [&_svg]:text-violet-hi' : 'text-fg-3')}>
              <Icon className="size-5" aria-hidden />{tr(label.split(' ').at(-1))}
            </Link>
          ))}
          <button type="button" onClick={() => setMore(true)} className="flex h-14 flex-col items-center justify-center gap-1 text-2xs text-fg-3"><MenuIcon className="size-5" aria-hidden />{tr('More')}</button>
        </nav>
        <Dialog open={more} onClose={() => setMore(false)} title={tr('Menu')}>
          <NavList onNavigate={() => setMore(false)} />
          <LanguageSwitch className="mt-4 !h-11 w-full [&_button]:text-sm" />
          <button type="button" onClick={signOut} className="mt-3 h-11 w-full rounded-md border border-line-strong text-sm text-fg-2">{tr('Sign out')}</button>
        </Dialog>
        <CommandPalette open={palette} onClose={() => setPalette(false)} />
      </ToastProvider>
    </ViewerContext.Provider>
  );
}
