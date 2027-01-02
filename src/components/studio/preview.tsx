'use client';
import { useEffect, useRef, useState } from 'react';
import { cx } from '../ui';
import { previewUrl, SANDBOX, useWidth } from './shared';
import { useTr } from '../i18n';

export type Device = 'desktop' | 'tablet' | 'mobile';
export const WIDTHS: Record<Device, number> = { desktop: 1440, tablet: 820, mobile: 390 };
export const DEVICE_LABEL: Record<Device, string> = { desktop: 'desktop', tablet: 'tablet', mobile: 'phone' };

const frameOf = (box: HTMLElement | null, version: string | null) => [...(box?.querySelectorAll('iframe') ?? [])].find((f) => f.dataset.version === version) ?? null;

/**
 * The live page at a real device width, scaled to fit. A new version loads behind the current one and takes its place when it
 * is ready, at the same scroll position, so editing does not flash or jump.
 */
export function Preview({ id, version, device, section }: { id: string; version: string; device: Device; section: { id: string; n: number } | null }) {
  const tr = useTr();
  const [ref, width] = useWidth<HTMLDivElement>();
  const [boxHeight, setBoxHeight] = useState(0);
  const [shown, setShown] = useState<string | null>(null);
  const scroll = useRef(0);
  const [offsets, setOffsets] = useState<Record<string, number>>({});
  if (offsets[version] === undefined) setOffsets({ ...(shown && offsets[shown] !== undefined ? { [shown]: offsets[shown]! } : {}), [version]: -1 });
  useEffect(() => {
    // The position is read when the new version starts to load, not while React renders.
    setOffsets((o) => (o[version] === -1 ? { ...o, [version]: scroll.current } : o));
  }, [version]);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const o = new ResizeObserver(() => setBoxHeight(el.clientHeight));
    o.observe(el);
    return () => o.disconnect();
  }, [ref]);
  useEffect(() => {
    const listen = (e: MessageEvent) => {
      const from = frameOf(ref.current, shown);
      if (from && e.source === from.contentWindow && e.data?.concept === 'scroll' && typeof e.data.y === 'number') scroll.current = e.data.y;
    };
    window.addEventListener('message', listen);
    return () => window.removeEventListener('message', listen);
  }, [ref, shown]);
  useEffect(() => {
    // The frame has an opaque origin, so the target cannot be named. The message holds nothing private.
    if (section) frameOf(ref.current, shown)?.contentWindow?.postMessage({ section: section.id }, '*');
    // Only a new request scrolls. A new version keeps the reader's place.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [section]);

  const w = WIDTHS[device];
  const scale = width ? Math.min(1, width / w) : 0;
  const list = [...new Set([shown, version])].filter((v): v is string => !!v);
  return (
    <div ref={ref} className="relative min-h-[34rem] flex-1 overflow-hidden rounded-lg border border-line bg-coal lg:min-h-0">
      {scale > 0 && boxHeight > 0 && list.map((v) => offsets[v] === undefined || offsets[v] === -1 ? null : (<iframe key={v} data-version={v} src={`${previewUrl(id, v)}#y=${offsets[v]}`} title={tr('Concept at {0} width', tr(DEVICE_LABEL[device]))} sandbox={SANDBOX}
          onLoad={() => v === version && setShown(v)} aria-hidden={v !== shown} tabIndex={v === shown ? 0 : -1}
          className={cx('absolute left-1/2 top-0 border-0 bg-white', v === shown ? 'z-10' : 'z-0', device !== 'desktop' && 'border-x border-line-strong')}
          style={{ width: w, height: boxHeight / scale, transform: `translateX(-50%) scale(${scale})`, transformOrigin: 'top center' }} />))}
      {!shown && <div className="skeleton absolute inset-0" aria-hidden />}
    </div>
  );
}
