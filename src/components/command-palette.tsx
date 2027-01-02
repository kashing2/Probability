'use client';
import { Command } from 'cmdk';
import { Building2, Compass, Plus } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { useApi, qs } from '@/lib/client';
import type { Business } from '@/lib/types';
import { Score } from './lead';
import { NAV_FLAT } from './nav';
import { useTr } from './i18n';

const item = 'flex cursor-pointer items-center gap-3 rounded-md px-3 py-2 text-sm text-fg-2 data-[selected=true]:bg-steel data-[selected=true]:text-fg [&_svg]:size-4 [&_svg]:text-fg-3';

export function CommandPalette({ open, onClose }: { open: boolean; onClose: () => void }) {
  const tr = useTr();
  const ref = useRef<HTMLDialogElement>(null);
  const router = useRouter();
  const [q, setQ] = useState('');
  const [term, setTerm] = useState('');
  useEffect(() => {
    const t = setTimeout(() => setTerm(q.trim()), 160);
    return () => clearTimeout(t);
  }, [q]);
  useEffect(() => {
    const d = ref.current;
    if (open && d && !d.open) d.showModal();
  }, [open]);
  const { data } = useApi<{ items: Business[] }>(open && term.length > 1 ? `/api/businesses${qs({ q: term, limit: 7 })}` : null);
  if (!open) return null;
  const close = () => { setQ(''); onClose(); };
  const go = (href: string) => { close(); router.push(href); };
  const nav = NAV_FLAT.filter((n) => !term || `${n.label} ${n.hint}`.toLowerCase().includes(term.toLowerCase()));
  return (
    <dialog ref={ref} aria-label={tr('Command palette')} onCancel={(e) => { e.preventDefault(); close(); }} onMouseDown={(e) => e.target === ref.current && close()}
      className="modal mx-auto mb-auto mt-[12vh] w-[min(40rem,calc(100vw-1.5rem))] overflow-hidden rounded-xl border border-line-strong bg-graphite p-0 shadow-2xl shadow-black">
      <Command shouldFilter={false} loop label={tr('Command palette')}>
        <Command.Input autoFocus value={q} onValueChange={setQ} placeholder={tr('Find a lead, open a page, or describe who you are looking for')} className="h-13 w-full border-b border-line bg-transparent px-4 text-base outline-none placeholder:text-fg-3" />
        <Command.List label={tr('Suggestions')} className="max-h-[56vh] overflow-y-auto p-1.5">
          {term.length > 2 && (<Command.Item value="discover-term" onSelect={() => go(`/discover${qs({ q: term })}`)} className={item}><Compass />{tr('Discover: “{0}”', term)}</Command.Item>)}
          {!!data?.items.length && term.length > 1 && (<Command.Group heading={tr('Leads')} className="[&_[cmdk-group-heading]]:px-3 [&_[cmdk-group-heading]]:py-1.5 [&_[cmdk-group-heading]]:text-xs [&_[cmdk-group-heading]]:text-fg-3">
              {data.items.map((b) => (
                <Command.Item key={b.id} value={b.id} onSelect={() => go(`/leads/${b.id}`)} className={item}>
                  <Building2 /><span className="min-w-0 flex-1 truncate">{b.name} <span className="text-fg-3">{tr.place(b)}</span></span><Score value={b.opportunity_score} confidence={b.score_confidence} />
                </Command.Item>
              ))}
            </Command.Group>)}
          <Command.Group heading={tr('Go to')} className="[&_[cmdk-group-heading]]:px-3 [&_[cmdk-group-heading]]:py-1.5 [&_[cmdk-group-heading]]:text-xs [&_[cmdk-group-heading]]:text-fg-3">
            {nav.map(({ href, label, hint, icon: Icon }) => (
              <Command.Item key={href} value={href} onSelect={() => go(href)} className={item}><Icon />{tr(label)}<span className="ml-auto text-xs text-fg-3 max-sm:hidden">{tr(hint)}</span></Command.Item>
            ))}
            {(!term || 'add new lead import'.includes(term.toLowerCase())) && (<Command.Item value="add" onSelect={() => go('/leads?add=1')} className={item}><Plus />{tr('Add or import leads')}</Command.Item>)}
          </Command.Group>
        </Command.List>
      </Command>
    </dialog>
  );
}
