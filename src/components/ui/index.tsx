'use client';
import clsx from 'clsx';
import { ChevronDown, X } from 'lucide-react';
import {
  createContext, useCallback, useContext, useEffect, useId, useRef, useState,
  type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode, type SelectHTMLAttributes, type TextareaHTMLAttributes
} from 'react';
import { useTr } from '../i18n';

export const cx = clsx;

/* ---------- actions ---------- */
type Variant = 'primary' | 'secondary' | 'ghost' | 'danger';
const VARIANT: Record<Variant, string> = {
  primary: 'bg-violet text-white hover:bg-[#9a47ff] active:bg-[#7a1ff0]',
  secondary: 'bg-slate text-fg border border-line-strong hover:bg-steel',
  ghost: 'text-fg-2 hover:text-fg hover:bg-slate',
  danger: 'bg-[#3a1518] text-[#ffb3b5] border border-[#5c2226] hover:bg-[#4a1a1e]'
};
export function buttonClass(variant: Variant = 'secondary', size: 'sm' | 'md' = 'md') {
  return cx(
    'inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap rounded-md font-medium transition-colors duration-150 disabled:opacity-45 disabled:pointer-events-none',
    size === 'sm' ? 'h-7 px-2.5 text-xs' : 'h-8.5 px-3.5 text-sm', VARIANT[variant]
  );
}
export function Button({ variant = 'secondary', size = 'md', busy, className, children, ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; size?: 'sm' | 'md'; busy?: boolean }) {
  return (
    <button type="button" {...p} disabled={p.disabled || busy} aria-busy={busy || undefined} className={cx(buttonClass(variant, size), className)}>
      {busy && <Spinner />}
      {children}
    </button>
  );
}
/** Icon-only button. `label` is required because there is no visible text. */
export function IconButton({ label, className, children, ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { label: string }) {
  return (
    <button type="button" aria-label={label} title={label} {...p} className={cx('inline-flex size-8 shrink-0 items-center justify-center rounded-md text-fg-3 transition-colors hover:bg-slate hover:text-fg disabled:opacity-40 [&_svg]:size-4', className)}>
      {children}
    </button>
  );
}
export const Spinner = ({ className }: { className?: string }) => (
  <span className={cx('inline-block size-3.5 animate-spin rounded-full border-2 border-current border-r-transparent', className)} aria-hidden />
);

/* ---------- forms ---------- */
const control = 'w-full rounded-md border border-line-strong bg-slate px-2.5 text-sm text-fg placeholder:text-fg-3 transition-colors hover:border-[#45454f] focus:border-violet-hi focus:outline-none disabled:opacity-50 max-md:text-base';
export const Input = ({ className, ...p }: InputHTMLAttributes<HTMLInputElement>) => <input {...p} className={cx(control, 'h-8.5', className)} />;
export const Textarea = ({ className, ...p }: TextareaHTMLAttributes<HTMLTextAreaElement>) => <textarea {...p} className={cx(control, 'min-h-20 py-2 leading-5', className)} />;
export const Select = ({ className, children, ...p }: SelectHTMLAttributes<HTMLSelectElement>) => (
  <span className={cx('relative inline-block w-full', className)}>
    <select {...p} className={cx(control, 'h-8.5 appearance-none pr-8')}>{children}</select>
    <ChevronDown className="pointer-events-none absolute right-2.5 top-1/2 size-3.5 -translate-y-1/2 text-fg-3" aria-hidden />
  </span>
);
export const Checkbox = ({ label, className, ...p }: InputHTMLAttributes<HTMLInputElement> & { label?: ReactNode }) => (
  <label className={cx('inline-flex cursor-pointer items-center gap-2 text-sm text-fg-2', className)}>
    <input type="checkbox" {...p} className="size-4 shrink-0 accent-violet" />
    {label}
  </label>
);
/** Label, control and message, wired together for assistive technology. The child receives the generated id. */
export function Field({ label, hint, error, children, className }: { label: string; hint?: ReactNode; error?: string | null; className?: string; children: (id: string) => ReactNode }) {
  const id = useId();
  return (
    <div className={cx('flex min-w-0 flex-col gap-1.5', className)}>
      <label htmlFor={id} className="text-xs font-medium text-fg-2">{label}</label>
      {children(id)}
      {error ? <p role="alert" className="text-xs text-bad">{error}</p> : hint ? <p className="text-xs text-fg-3">{hint}</p> : null}
    </div>
  );
}

/* ---------- display ---------- */
export const Panel = ({ title, action, children, className, bodyClass }: { title?: ReactNode; action?: ReactNode; children: ReactNode; className?: string; bodyClass?: string }) => (
  <section className={cx('panel min-w-0', className)}>
    {(title || action) && (<header className="flex min-h-11 items-center justify-between gap-3 border-b border-line px-4 py-2">
        <h2 className="min-w-0 truncate text-sm">{title}</h2>
        {action}
      </header>)}
    <div className={bodyClass ?? 'p-4'}>{children}</div>
  </section>
);
export const Badge = ({ children, color, className, title }: { children: ReactNode; color?: string; className?: string; title?: string }) => (
  <span title={title} className={cx('inline-flex h-5 max-w-full items-center gap-1.5 whitespace-nowrap rounded bg-slate px-1.5 text-2xs font-medium text-fg-2', className)}>
    {color && <span className="size-1.5 shrink-0 rounded-full" style={{ background: color }} aria-hidden />}
    {children}
  </span>
);
/** Says plainly that nothing is here, and what to do about it. */
export const Empty = ({ title, children, action }: { title: string; children?: ReactNode; action?: ReactNode }) => (
  <div className="flex flex-col items-center gap-2 px-6 py-14 text-center">
    <p className="text-base font-medium">{title}</p>
    {children && <p className="max-w-md text-sm text-fg-3">{children}</p>}
    {action && <div className="mt-2 flex flex-wrap justify-center gap-2">{action}</div>}
  </div>
);
export const Skeleton = ({ className }: { className?: string }) => <div className={cx('skeleton', className)} aria-hidden />;
export const ErrorNote = ({ children, onRetry }: { children: ReactNode; onRetry?: () => void }) => {
  const tr = useTr();
  return (
  <div role="alert" className="flex flex-wrap items-center justify-between gap-3 rounded-md border border-[#5c2226] bg-[#1f0f11] px-3 py-2 text-sm text-[#ffb3b5]">
    <span>{children}</span>
    {onRetry && <Button size="sm" onClick={onRetry}>{tr('Try again')}</Button>}
  </div>
);
};
export function PageHeader({ title, description, actions }: { title: ReactNode; description?: ReactNode; actions?: ReactNode }) {
  return (
    <header className="mb-5 flex flex-wrap items-end justify-between gap-x-6 gap-y-3">
      <div className="min-w-0">
        <h1 className="text-xl leading-7">{title}</h1>
        {description && <p className="mt-0.5 max-w-2xl text-sm text-fg-3">{description}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </header>
  );
}

/* ---------- navigation inside a page ---------- */
export function Tabs<T extends string>({ value, onChange, items, label }: { value: T; onChange: (v: T) => void; label: string; items: { id: T; label: ReactNode; count?: number }[] }) {
  return (
    <div role="tablist" aria-label={label} className="flex gap-4 overflow-x-auto border-b border-line">
      {items.map((t) => (
        <button key={t.id} type="button" role="tab" aria-selected={value === t.id} onClick={() => onChange(t.id)}
          className={cx('-mb-px flex h-9 shrink-0 items-center gap-1.5 border-b-2 text-sm transition-colors', value === t.id ? 'border-violet text-fg' : 'border-transparent text-fg-3 hover:text-fg')}>
          {t.label}
          {t.count !== undefined && <span className="tnum text-xs text-fg-3">{t.count}</span>}
        </button>
      ))}
    </div>
  );
}
export function Segmented<T extends string>({ value, onChange, items, label }: { value: T; onChange: (v: T) => void; label: string; items: { id: T; label: ReactNode }[] }) {
  return (
    <div role="group" aria-label={label} className="inline-flex h-8.5 rounded-md border border-line-strong bg-coal p-0.5">
      {items.map((t) => (
        <button key={t.id} type="button" aria-pressed={value === t.id} onClick={() => onChange(t.id)}
          className={cx('flex items-center gap-1.5 rounded px-2.5 text-xs font-medium transition-colors [&_svg]:size-3.5', value === t.id ? 'bg-steel text-fg' : 'text-fg-3 hover:text-fg')}>
          {t.label}
        </button>
      ))}
    </div>
  );
}

/* ---------- overlays, built on <dialog> for focus trapping and Escape ---------- */
export function Dialog({ open, onClose, title, children, footer, size = 'md', side }: { open: boolean; onClose: () => void; title: ReactNode; children: ReactNode; footer?: ReactNode; size?: 'sm' | 'md' | 'lg'; /** Slide in from the right instead of centring. */ side?: boolean }) {
  const tr = useTr();
  const ref = useRef<HTMLDialogElement>(null);
  const id = useId();
  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (open && !d.open) {
      d.showModal();
      // With a keyboard at hand, start in the first field rather than on Close. On a phone that would pop the keyboard up.
      if (matchMedia('(pointer: fine)').matches) d.querySelector<HTMLElement>('[data-dialog-body] :is(input:not([type=checkbox], [type=radio], [type=file]), textarea):enabled')?.focus();
    }
    if (!open && d.open) d.close();
  }, [open]);
  if (!open) return null;
  const width = { sm: 'max-w-sm', md: 'max-w-lg', lg: 'max-w-3xl' }[size];
  return (
    <dialog ref={ref} aria-labelledby={id} onCancel={(e) => { e.preventDefault(); onClose(); }} onMouseDown={(e) => e.target === ref.current && onClose()}
      className={cx('w-full border border-line-strong bg-graphite p-0', side ? `sheet ml-auto mr-0 my-0 h-dvh max-h-dvh ${width} border-y-0 border-r-0` : `modal m-auto max-h-[88dvh] ${width} rounded-xl max-sm:mb-0 max-sm:max-w-full max-sm:rounded-b-none`)}>
      <div className={cx('flex flex-col', side ? 'h-dvh' : 'max-h-[88dvh]')}>
        <header className="flex items-center justify-between gap-3 border-b border-line px-4 py-2.5">
          <h2 id={id} className="min-w-0 truncate text-base">{title}</h2>
          <IconButton label={tr('Close')} onClick={onClose}><X /></IconButton>
        </header>
        <div data-dialog-body className="min-h-0 flex-1 overflow-y-auto p-4">{children}</div>
        {footer && <footer className="flex flex-wrap justify-end gap-2 border-t border-line px-4 py-3">{footer}</footer>}
      </div>
    </dialog>
  );
}

/** Small anchored menu. Closes on outside click, Escape or selection. */
export function Menu({ trigger, children, align = 'end', label }: { trigger: ReactNode; /** Name for a trigger that shows only an icon. A trigger with text names itself. */ label?: string; children: (close: () => void) => ReactNode; align?: 'start' | 'end' }) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const away = (e: MouseEvent) => !ref.current?.contains(e.target as Node) && setOpen(false);
    const key = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', away);
    document.addEventListener('keydown', key);
    return () => { document.removeEventListener('mousedown', away); document.removeEventListener('keydown', key); };
  }, [open]);
  return (
    <div ref={ref} className="relative">
      <button type="button" aria-haspopup="menu" aria-expanded={open} aria-label={label} onClick={() => setOpen((o) => !o)}>{trigger}</button>
      {open && (<div role="menu" className={cx('absolute top-full z-40 mt-1 max-h-80 min-w-48 overflow-y-auto rounded-lg border border-line-strong bg-graphite p-1 shadow-2xl shadow-black', align === 'end' ? 'right-0' : 'left-0')}>
          {children(() => setOpen(false))}
        </div>)}
    </div>
  );
}
export const MenuItem = ({ children, danger, className, ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { danger?: boolean }) => (
  <button type="button" role="menuitem" {...p} className={cx('flex w-full items-center gap-2 rounded px-2 py-1.5 text-left text-sm transition-colors hover:bg-steel disabled:opacity-40 [&_svg]:size-3.5', danger ? 'text-bad' : 'text-fg-2 hover:text-fg', className)}>{children}</button>
);

/* ---------- toasts ---------- */
interface Toast { id: number; text: string; tone: 'ok' | 'error'; action?: { label: string; run: () => void } }
const ToastContext = createContext<(text: string, o?: { tone?: 'ok' | 'error'; action?: Toast['action'] }) => void>(() => {});
export const useToast = () => useContext(ToastContext);
export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Toast[]>([]);
  const next = useRef(1);
  const push = useCallback((text: string, o: { tone?: 'ok' | 'error'; action?: Toast['action'] } = {}) => {
    const id = next.current++;
    setItems((x) => [...x.slice(-2), { id, text, tone: o.tone ?? 'ok', action: o.action }]);
    setTimeout(() => setItems((x) => x.filter((t) => t.id !== id)), o.tone === 'error' ? 8000 : 4500);
  }, []);
  return (
    <ToastContext.Provider value={push}>
      {children}
      <div aria-live="polite" className="pointer-events-none fixed inset-x-3 bottom-20 z-50 flex flex-col items-center gap-2 md:bottom-5">
        {items.map((t) => (
          <div key={t.id} className={cx('pointer-events-auto flex max-w-md items-center gap-3 rounded-lg border px-3.5 py-2 text-sm shadow-xl shadow-black/60', t.tone === 'error' ? 'border-[#5c2226] bg-[#1f0f11] text-[#ffb3b5]' : 'border-line-strong bg-steel text-fg')}>
            <span>{t.text}</span>
            {t.action && <button type="button" className="font-medium text-violet-soft hover:underline" onClick={t.action.run}>{t.action.label}</button>}
          </div>
        ))}
      </div>
    </ToastContext.Provider>
  );
}
