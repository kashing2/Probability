'use client';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { directionById } from '@/lib/concepts/directions';
import type { ClaimHit } from '@/lib/concepts/guard';
import { LANG_LABEL, type ConceptContent, type ConceptFacts, type DirectionId, type Lang } from '@/lib/concepts/schema';
import type { WebsiteStatus } from '@/lib/stages';
import { cx } from '../ui';

export interface ConceptItem {
  id: string; business_id: string; business_name: string; title: string; direction: DirectionId; language: Lang; engine: string;
  city: string | null; state: string | null; industry: string | null; is_sample: boolean; updated_at: string; active_links: number; views: number;
}
export interface FileRow { id: string; label: string; name: string; width: number | null; height: number | null; created_at: string }
export interface JobRow { id: string; kind: 'concept_screenshots' | 'concept_export'; status: 'queued' | 'running' | 'succeeded' | 'failed' | 'cancelled'; progress: { message?: string; done?: number; total?: number }; error: string | null; created_at: string }
export interface Detail {
  concept: { id: string; business_id: string; title: string; direction: DirectionId; language: Lang; content: ConceptContent; engine: string; created_at: string; updated_at: string };
  facts: ConceptFacts;
  edited: boolean;
  claims: ClaimHit[];
  files: FileRow[];
  jobs: JobRow[];
  business: { id: string; name: string; industry: string | null; is_sample: boolean; do_not_contact: boolean; website_url: string | null; website_status: WebsiteStatus; website_checked_at: string | null };
  site: { id: string; url: string; finished_at: string; files: FileRow[] } | null;
  factory: { configured: boolean; sent: { at: string; reference: string | null } | null };
}

/** Generated pages run in an opaque origin: they can show a menu or a date picker but never reach this application. */
export const SANDBOX = 'allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox';
export const previewUrl = (id: string, v: string | number) => `/api/concepts/${id}/preview?v=${encodeURIComponent(v)}`;
export const trialUrl = (business: string, d: DirectionId, l: Lang) => `/api/concepts/trial?business=${business}&direction=${d}&language=${l}`;
export const madeBy = (engine: string) => (engine.startsWith('ai:') ? 'AI wording, checked by rules' : 'Built-in trade wording');
export const describe = (c: { direction: DirectionId; language: Lang }) => `${directionById[c.direction].label}, ${LANG_LABEL[c.language]}`;

export function useWidth<T extends HTMLElement>() {
  const ref = useRef<T>(null);
  const [width, set] = useState(0);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const o = new ResizeObserver(([e]) => set(e!.contentRect.width));
    o.observe(el);
    return () => o.disconnect();
  }, []);
  return [ref, width] as const;
}

/** The first screen of a page, drawn at desktop width and scaled down. A real rendering, not a picture of one. */
export function Thumb({ src, title, className, ratio = 16 / 10 }: { src: string | null; title: string; className?: string; ratio?: number }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const [loaded, setLoaded] = useState<string | null>(null);
  const height = 1440 / ratio;
  return (
    <div ref={ref} className={cx('relative overflow-hidden bg-coal', className)} style={{ aspectRatio: ratio }}>
      {width > 0 && src && (
        <iframe src={src} title={title} loading="lazy" tabIndex={-1} aria-hidden sandbox="allow-scripts" onLoad={() => setLoaded(src)}
          className={cx('pointer-events-none absolute left-0 top-0 origin-top-left border-0 transition-opacity duration-300', loaded === src ? 'opacity-100' : 'opacity-0')} style={{ width: 1440, height, transform: `scale(${width / 1440})` }} />
      )}
      {loaded !== src && <div className="skeleton absolute inset-0 !rounded-none" aria-hidden />}
    </div>
  );
}
export const Note = ({ children, tone = 'plain' }: { children: ReactNode; tone?: 'plain' | 'warn' }) => (
  <p className={cx('rounded-md border px-3 py-2 text-xs leading-5', tone === 'warn' ? 'border-[#4d3a14] bg-[#1d170b] text-[#e6c37a]' : 'border-line bg-coal text-fg-3')}>{children}</p>
);
