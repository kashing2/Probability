'use client';
import Link from 'next/link';
import { SampleBadge } from '../lead';
import { describe, previewUrl, Thumb, type ConceptItem } from './shared';
import { useTr } from '../i18n';

export function ConceptCard({ c, showBusiness = true }: { c: ConceptItem; showBusiness?: boolean }) {
  const tr = useTr();
  const Heading = showBusiness ? 'h2' : 'h3';
  return (
    <article className="group relative min-w-0 overflow-hidden rounded-lg border border-line bg-graphite transition-colors hover:border-line-strong">
      <Thumb src={previewUrl(c.id, c.updated_at)} title={tr('Preview of {0}', c.title)} />
      <div className="border-t border-line px-3 py-2.5">
        <Heading className="truncate text-sm">
          {/* The link covers the card, so the preview is part of the target. */}
          <Link href={`/studio/${c.id}`} className="after:absolute after:inset-0">{showBusiness ? c.business_name : c.title}</Link>
        </Heading>
        <p className="mt-0.5 truncate text-xs text-fg-3">{tr(describe(c))}</p>
        <div className="mt-2 flex items-center justify-between gap-2 text-xs text-fg-3">
          <span>{c.active_links ? tr('{0} active {1}, {2} {3}', c.active_links, c.active_links === 1 ? 'link' : 'links', c.views, c.views === 1 ? 'view' : 'views') : tr('Not shared')}</span>
          {c.is_sample ? <SampleBadge /> : <span>{tr.ago(c.updated_at)}</span>}
        </div>
      </div>
    </article>
  );
}
