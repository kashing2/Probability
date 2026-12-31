'use client';
import { Plus, X } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import type { ClaimHit } from '@/lib/concepts/guard';
import type { ConceptContent, ConceptFacts } from '@/lib/concepts/schema';
import Link from 'next/link';
import { Button, Field, IconButton, Input, Textarea } from '../ui';
import type { Save } from './editor';
import { madeBy, Note } from './shared';

type SectionKey = 'hero' | 'services' | 'about' | 'steps' | 'booking' | 'contact';
/** Id of the matching element on the generated page. */
const TARGET: Record<SectionKey, string> = { hero: 'main', services: 'services', about: 'about', steps: 'steps', booking: 'booking', contact: 'contact' };

export function TextTab({ content: c, facts, claims, engine, errors, write, save, onSection }: { content: ConceptContent; facts: ConceptFacts; claims: ClaimHit[]; engine: string; errors: Record<string, string>; write: boolean; save: Save; onSection: (s: string) => void }) {
  const [open, setOpen] = useState<SectionKey | null>('hero');
  const set = <K extends SectionKey>(k: K, v: Partial<ConceptContent[K]>) => save({ content: { ...c, [k]: { ...c[k], ...v } } });
  const flag = (path: string) => { const h = claims.find((x) => x.path === path); return h ? <span className="text-[#e6c37a]">This mentions {h.what}. Keep it only if the owner has confirmed it.</span> : undefined; };
  const line = (label: string, path: string, value: string, on: (v: string) => void, max: number) => (
    <Field label={label} error={errors[path]} hint={flag(path)}>{(id) => <Input id={id} value={value} maxLength={max} onChange={(e) => on(e.target.value)} />}</Field>
  );
  const area = (label: string, path: string, value: string, on: (v: string) => void, max: number, rows = 3) => (
    <Field label={label} error={errors[path]} hint={flag(path)}>{(id) => <Textarea id={id} rows={rows} value={value} maxLength={max} onChange={(e) => on(e.target.value)} className="!min-h-0" />}</Field>
  );
  const group = (k: SectionKey, label: string, children: ReactNode) => (
    <details open={open === k} className="group border-b border-line last:border-0">
      <summary onClick={(e) => { e.preventDefault(); const next = open === k ? null : k; setOpen(next); if (next) onSection(TARGET[k]); }} className="flex h-10 cursor-pointer list-none items-center justify-between text-sm font-medium [&::-webkit-details-marker]:hidden">
        {label}<Plus className="size-3.5 text-fg-3 transition-transform group-open:rotate-45" aria-hidden />
      </summary>
      <div className="flex flex-col gap-3 pb-4">{children}</div>
    </details>
  );
  /** Services and steps share the same editor: a name, a line of text, add and remove. */
  const items = (k: 'services' | 'steps', noun: string, min: number, max: number) => {
    const list = c[k].items;
    const put = (next: typeof list) => set(k, { items: next });
    return (
      <>
        <ol className="flex flex-col gap-2.5">
          {list.map((x, i) => (
            <li key={i} className="flex flex-col gap-1.5 rounded-md border border-line p-2">
              <div className="flex gap-1">
                <Input aria-label={`${noun} ${i + 1}, name`} value={x.name} maxLength={k === 'steps' ? 50 : 60} onChange={(e) => put(list.map((y, n) => (n === i ? { ...y, name: e.target.value } : y)))} />
                {list.length > min && <IconButton label={`Remove ${x.name || noun.toLowerCase()}`} onClick={() => put(list.filter((_, n) => n !== i))} className="size-8.5"><X /></IconButton>}
              </div>
              <Textarea aria-label={`${noun} ${i + 1}, text`} rows={2} value={x.text} maxLength={180} onChange={(e) => put(list.map((y, n) => (n === i ? { ...y, text: e.target.value } : y)))} className="!min-h-0" />
              {(['name', 'text'] as const).map((f) => { const p = `${k}.items.${i}.${f}`; return errors[p] ? <p key={f} role="alert" className="text-xs text-bad">{errors[p]}</p> : flag(p) ? <p key={f} className="text-xs">{flag(p)}</p> : null; })}
            </li>
          ))}
        </ol>
        {list.length < max && <Button size="sm" onClick={() => put([...list, { name: `New ${noun.toLowerCase()}`, text: '[[To be confirmed]]' }])}><Plus className="size-3.5" />Add a {noun.toLowerCase()}</Button>}
      </>
    );
  };
  return (
    <fieldset disabled={!write} className="flex min-w-0 flex-col gap-4">
      <Note>{madeBy(engine)}. Text in [[double brackets]] appears underlined as something the owner still has to confirm.</Note>
      {claims.length > 0 && <Note tone="warn">{claims.length === 1 ? 'One text states' : `${claims.length} texts state`} something that the record does not show. Keep {claims.length === 1 ? 'it' : 'them'} only if the owner has confirmed.</Note>}
      <div>
        {group('hero', 'Opening screen', <>
          {line('Name in the masthead', 'brand', c.brand, (v) => save({ content: { ...c, brand: v } }), 60)}
          {area('Headline', 'hero.title', c.hero.title, (v) => set('hero', { title: v }), 90, 2)}
          {area('Introduction', 'hero.text', c.hero.text, (v) => set('hero', { text: v }), 280)}
          <div className="grid grid-cols-2 gap-2">{line('Main button', 'hero.cta', c.hero.cta, (v) => set('hero', { cta: v }), 32)}{line('Second link', 'hero.more', c.hero.more, (v) => set('hero', { more: v }), 32)}</div>
        </>)}
        {group('services', 'Services', <>{line('Heading', 'services.title', c.services.title, (v) => set('services', { title: v }), 70)}{items('services', 'Service', 1, 8)}</>)}
        {group('about', 'About', <>
          {line('Heading', 'about.title', c.about.title, (v) => set('about', { title: v }), 90)}
          {area('Text', 'about.text', c.about.text, (v) => set('about', { text: v }), 600, 5)}
          {area('For the owner to fill in', 'about.story', c.about.story, (v) => set('about', { story: v }), 300)}
        </>)}
        {group('steps', 'How it works', <>{line('Heading', 'steps.title', c.steps.title, (v) => set('steps', { title: v }), 70)}{items('steps', 'Step', 2, 4)}</>)}
        {group('booking', 'Form', <>
          {line('Heading', 'booking.title', c.booking.title, (v) => set('booking', { title: v }), 70)}
          {area('Text', 'booking.text', c.booking.text, (v) => set('booking', { text: v }), 280)}
          {line('Button', 'booking.button', c.booking.button, (v) => set('booking', { button: v }), 32)}
          <p className="text-xs leading-5 text-fg-3">The form is a demonstration. It sends nothing, and says so before and after it is used.</p>
        </>)}
        {group('contact', 'Contact', <>
          {line('Heading', 'contact.title', c.contact.title, (v) => set('contact', { title: v }), 70)}
          <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-1 text-xs">
            {([['Address', facts.address], ['Phone', facts.phone], ['Hours', facts.hours]] as const).map(([k, v]) => <div key={k} className="contents"><dt className="text-fg-3">{k}</dt><dd className={v ? 'text-fg-2' : 'text-fg-3'}>{v ?? 'Not in the record. Shown as to be confirmed.'}</dd></div>)}
          </dl>
          <p className="text-xs leading-5 text-fg-3">These come from the business record. <Link href={`/leads/${facts.id}`} className="text-violet-soft hover:underline">Correct them on the lead</Link></p>
        </>)}
      </div>
    </fieldset>
  );
}
