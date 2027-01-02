'use client';
import { Check, ExternalLink, Pencil, Plus, UserRound, X } from 'lucide-react';
import { useRef, useState, type KeyboardEvent, type ReactNode } from 'react';
import { useApi } from '@/lib/client';
import type { Member } from '@/lib/types';
import { cx, Input } from '../ui';
import { Popover } from './popover';
import { useTr } from '../i18n';

const HUES = ['#5b93ea', '#3fb3b0', '#b08a4a', '#8b5cf6', '#c67a5b', '#5f9e6e', '#b0628f'];
export function Avatar({ name, className }: { name?: string | null; className?: string }) {
  if (!name) return <span className={cx('inline-flex size-5 shrink-0 items-center justify-center rounded-full border border-dashed border-line-strong text-fg-3', className)}><UserRound className="size-3" aria-hidden /></span>;
  const hue = HUES[[...name].reduce((s, c) => s + c.codePointAt(0)!, 0) % HUES.length];
  const initials = name.split(/\s+/).slice(0, 2).map((w) => [...w][0]).join('').toUpperCase();
  return <span title={name} className={cx('inline-flex size-5 shrink-0 items-center justify-center rounded-full text-[9px] font-semibold text-white', className)} style={{ background: `color-mix(in srgb, ${hue} 55%, #121215)` }} aria-hidden>{initials}</span>;
}

/** Shows the person and hides a native select on top of it. */
export function AssigneePicker({ value, members, onPick, label, compact, disabled }: { value: string | null; members: Member[]; onPick: (id: string | null) => void; label: string; compact?: boolean; disabled?: boolean }) {
  const tr = useTr();
  const who = members.find((m) => m.id === value);
  return (
    <span className="group/a relative inline-flex min-w-0 max-w-full items-center rounded has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-violet-hi">
      <span className={cx('flex h-6 min-w-0 items-center gap-1.5 rounded text-xs transition-colors', !compact && 'px-1 group-hover/a:bg-steel')}>
        <Avatar name={who?.name} />
        {!compact && <span className={cx('truncate', who ? 'text-fg-2' : 'text-fg-3')}>{who?.name ?? tr('Nobody')}</span>}
      </span>
      {!disabled && (<select aria-label={tr(label)} value={value ?? ''} onChange={(e) => onPick(e.target.value || null)} className="absolute inset-0 w-full cursor-pointer opacity-0">
          <option value="">{tr('Nobody')}</option>
          {members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
        </select>)}
    </span>
  );
}

export const Tag = ({ children, onRemove }: { children: string; onRemove?: () => void }) => {
  const tr = useTr();
  return (
  <span className="inline-flex h-5 max-w-40 items-center gap-1 rounded border border-line-strong px-1.5 text-2xs text-fg-2">
    <span className="truncate">{children}</span>
    {onRemove && <button type="button" aria-label={tr('Remove {0}', children)} onClick={onRemove} className="-mr-0.5 rounded text-fg-3 hover:text-fg"><X className="size-3" /></button>}
  </span>
);
};

/** Text box that turns words into tags and suggests the ones already in use. */
export function TagInput({ value, onChange, id, autoFocus }: { value: string[]; onChange: (v: string[]) => void; id?: string; autoFocus?: boolean }) {
  const tr = useTr();
  const [text, setText] = useState('');
  const { data } = useApi<{ items: { tag: string; count: number }[] }>('/api/tags');
  const add = (t: string) => {
    const clean = t.trim().slice(0, 40);
    if (clean && !value.some((v) => v.toLowerCase() === clean.toLowerCase())) onChange([...value, clean]);
    setText('');
  };
  const key = (e: KeyboardEvent) => {
    if ((e.key === 'Enter' || e.key === ',') && text.trim()) { e.preventDefault(); add(text); }
    if (e.key === 'Backspace' && !text && value.length) onChange(value.slice(0, -1));
  };
  const suggestions = (data?.items ?? []).filter((t) => !value.includes(t.tag) && t.tag.toLowerCase().includes(text.trim().toLowerCase())).slice(0, 6);
  return (
    <div>
      <div className="flex min-h-8.5 flex-wrap items-center gap-1 rounded-md border border-line-strong bg-slate px-1.5 py-1 focus-within:border-violet-hi">
        {value.map((t) => <Tag key={t} onRemove={() => onChange(value.filter((v) => v !== t))}>{t}</Tag>)}
        <input id={id} autoFocus={autoFocus} value={text} maxLength={40} onChange={(e) => setText(e.target.value)} onKeyDown={key} onBlur={() => add(text)} placeholder={value.length ? '' : tr('Type a tag and press Enter')} aria-label={tr('Add a tag')}
          className="h-6 min-w-24 flex-1 bg-transparent px-1 text-sm outline-none placeholder:text-fg-3 max-md:text-base" />
      </div>
      {suggestions.length > 0 && (<div className="mt-1.5 flex flex-wrap gap-1">
          {suggestions.map((t) => (
            // mousedown, because blur would first add the half-typed text
            <button key={t.tag} type="button" onMouseDown={(e) => { e.preventDefault(); add(t.tag); }} className="inline-flex h-5 items-center gap-1 rounded bg-slate px-1.5 text-2xs text-fg-3 hover:bg-steel hover:text-fg"><Plus className="size-2.5" aria-hidden />{t.tag}</button>
          ))}
        </div>)}
    </div>
  );
}

/** Tags in a table cell. Opens an editor and saves once, when it closes. */
export function TagCell({ value, onSave, label, max = 2, disabled }: { value: string[]; onSave: (v: string[]) => void; label: string; max?: number; disabled?: boolean }) {
  const tr = useTr();
  const ref = useRef<HTMLButtonElement>(null);
  const [draft, setDraft] = useState<string[] | null>(null);
  const close = () => {
    if (draft && draft.join('\n') !== value.join('\n')) onSave(draft);
    setDraft(null);
  };
  const shown = draft ?? value;
  return (
    <>
      <button ref={ref} type="button" disabled={disabled} aria-label={tr('{0}: {1}', label, value.join(', ') || tr('None').toLowerCase())} onClick={() => (draft ? close() : setDraft(value))} className="group/t flex h-6 w-full min-w-0 items-center gap-1 rounded text-left disabled:cursor-default">
        {shown.slice(0, max).map((t) => <Tag key={t}>{t}</Tag>)}
        {shown.length > max && <span className="tnum text-2xs text-fg-3">+{shown.length - max}</span>}
        {!shown.length && !disabled && <span className="text-2xs text-fg-3 opacity-0 transition-opacity group-hover/t:opacity-100 group-focus-visible/t:opacity-100">{tr('Add tag')}</span>}
      </button>
      {draft && <Popover anchor={ref} onClose={close} label={tr(label)} className="w-72"><div className="p-2.5"><TagInput autoFocus value={draft} onChange={setDraft} /></div></Popover>}
    </>
  );
}

/** Text in a table cell. Click or Enter to edit, Enter to save, Escape to leave it as it was. */
export function InlineText({ value, onSave, label, placeholder, href, display, disabled, type = 'text' }: { value: string | null; onSave: (v: string | null) => Promise<boolean>; label: string; placeholder: string; href?: string; display?: ReactNode; disabled?: boolean; type?: string }) {
  const tr = useTr();
  const [draft, setDraft] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const done = useRef(false);
  const save = async () => {
    if (done.current || draft === null) return;
    const next = draft.trim();
    if (next === (value ?? '')) return setDraft(null);
    done.current = true;
    setBusy(true);
    // A refused value stays in the box, so it can be corrected.
    if (await onSave(next || null)) setDraft(null);
    setBusy(false);
    done.current = false;
  };
  if (draft !== null)
    return (
      <Input autoFocus type={type} value={draft} aria-label={tr(label)} aria-busy={busy} readOnly={busy} className="h-7 px-1.5 text-xs" onFocus={(e) => e.target.select()} onChange={(e) => setDraft(e.target.value)} onBlur={save}
        onKeyDown={(e) => { if (e.key === 'Enter') save(); if (e.key === 'Escape') { e.stopPropagation(); setDraft(null); } }} />
    );
  return (
    <span className="group/i flex h-7 min-w-0 items-center gap-1">
      <button type="button" disabled={disabled} onClick={() => setDraft(value ?? '')} aria-label={tr('{0}: {1}. Edit', tr(label), typeof display === 'string' ? display : value ?? placeholder ?? tr('empty'))} className="flex h-full min-w-0 flex-1 items-center gap-1.5 rounded text-left disabled:cursor-default">
        {value ? <span className="truncate text-fg-2">{display ?? value}</span> : <span className="text-fg-3">{disabled ? '' : placeholder}</span>}
        {!disabled && value && <Pencil className="size-3 shrink-0 text-fg-3 opacity-0 transition-opacity group-hover/i:opacity-100" aria-hidden />}
      </button>
      {href && <a href={href} target={href.startsWith('http') ? '_blank' : undefined} rel="noopener noreferrer" aria-label={tr('Open {0}', value)} className="shrink-0 rounded p-1 text-fg-3 opacity-0 transition-opacity hover:text-fg focus-visible:opacity-100 group-hover/i:opacity-100"><ExternalLink className="size-3" /></a>}
    </span>
  );
}

/** Row of a multi-select list. */
export const Option = ({ checked, onClick, children, count }: { checked: boolean; onClick: () => void; children: ReactNode; count?: number }) => (
  <button type="button" role="checkbox" aria-checked={checked} onClick={onClick} className="flex min-h-8 w-full items-center gap-2 rounded px-2 text-left text-sm text-fg-2 transition-colors hover:bg-steel hover:text-fg max-md:min-h-10">
    <span className={cx('flex size-3.5 shrink-0 items-center justify-center rounded-[3px] border', checked ? 'border-violet bg-violet text-white' : 'border-line-strong')}>{checked && <Check className="size-2.5" strokeWidth={3} aria-hidden />}</span>
    <span className="flex min-w-0 flex-1 items-center gap-2 truncate">{children}</span>
    {count !== undefined && <span className="tnum text-2xs text-fg-3">{count}</span>}
  </button>
);
