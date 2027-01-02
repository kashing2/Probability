'use client';
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from 'react';
import { MoreHorizontal } from 'lucide-react';
import { cx, IconButton } from '../ui';
import { useTr } from '../i18n';

/**
 * Panel anchored to an element. It uses the browser's top layer, so a scrolling table or an open dialog cannot
 * clip or cover it. Closes on Escape, on a click elsewhere and when the page behind it scrolls.
 */
export function Popover({ anchor, onClose, children, className, label, align = 'start' }: { anchor: RefObject<HTMLElement | null>; onClose: () => void; children: ReactNode; className?: string; label: string; align?: 'start' | 'end' }) {
  const tr = useTr();
  const ref = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState<{ top: number; left: number } | null>(null);
  const close = useRef(onClose);
  useEffect(() => { close.current = onClose; });
  useLayoutEffect(() => {
    const el = ref.current;
    const a = anchor.current?.getBoundingClientRect();
    if (!el || !a) return;
    if (!el.matches(':popover-open')) el.showPopover();
    const place = () => {
      const { offsetWidth: w, offsetHeight: h } = el;
      const below = a.bottom + 4;
      const top = below + h > innerHeight - 8 && a.top - h - 4 > 8 ? a.top - h - 4 : Math.min(below, Math.max(8, innerHeight - h - 8));
      setPos({ top, left: Math.max(8, Math.min(align === 'end' ? a.right - w : a.left, innerWidth - w - 8)) });
    };
    place();
    const size = new ResizeObserver(place);
    size.observe(el);
    return () => size.disconnect();
  }, [anchor, align]);
  useEffect(() => {
    const from = anchor.current;
    const el = ref.current;
    el?.querySelector<HTMLElement>('[autofocus], input, select, textarea, button')?.focus({ preventScroll: true });
    const away = (e: Event) => !el?.contains(e.target as Node) && !from?.contains(e.target as Node) && close.current();
    const key = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      e.preventDefault();
      e.stopPropagation();
      close.current();
    };
    document.addEventListener('mousedown', away);
    document.addEventListener('scroll', away, true);
    document.addEventListener('keydown', key, true);
    return () => {
      document.removeEventListener('mousedown', away);
      document.removeEventListener('scroll', away, true);
      document.removeEventListener('keydown', key, true);
      // Give focus back only when it would otherwise be lost.
      if (!document.activeElement || document.activeElement === document.body || el?.contains(document.activeElement)) (from?.matches('button') ? from : from?.querySelector('button'))?.focus({ preventScroll: true });
    };
  }, [anchor]);
  return (
    <div ref={ref} popover="manual" role="dialog" aria-label={tr(label)} style={{ position: 'fixed', inset: 'auto', margin: 0, top: pos?.top ?? 0, left: pos?.left ?? 0, visibility: pos ? 'visible' : 'hidden' }}
      className={cx('max-h-[min(26rem,calc(100dvh-1rem))] w-64 max-w-[calc(100vw-1rem)] flex-col overflow-hidden rounded-lg border border-line-strong bg-graphite p-0 text-fg shadow-2xl shadow-black [&:popover-open]:flex', className)}>
      {children}
    </div>
  );
}

/** "More" button with a menu that is never clipped by the list it sits in. */
export function RowMenu({ label, children, className, trigger }: { label: string; className?: string; trigger?: (toggle: () => void, open: boolean) => ReactNode; children: (close: () => void) => ReactNode }) {
  const tr = useTr();
  const ref = useRef<HTMLSpanElement>(null);
  const [open, setOpen] = useState(false);
  const toggle = () => setOpen((o) => !o);
  const close = () => setOpen(false);
  return (
    <span ref={ref} className={cx('inline-flex shrink-0', className)}>
      {trigger ? trigger(toggle, open) : <IconButton label={tr(label)} aria-haspopup="menu" aria-expanded={open} onClick={toggle}><MoreHorizontal /></IconButton>}
      {open && <Popover anchor={ref} onClose={close} label={tr(label)} align="end" className="w-48"><div role="menu" className="overflow-y-auto p-1">{children(close)}</div></Popover>}
    </span>
  );
}
