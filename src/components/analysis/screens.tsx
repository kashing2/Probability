'use client';
import { useState } from 'react';
import { Dialog, Segmented } from '../ui';
import type { ShotFile } from './shared';
import { useTr } from '../i18n';

const VIEWS = [{ id: 'desktop', label: 'Desktop', px: '1440 px wide' }, { id: 'tablet', label: 'Tablet', px: '820 px wide' }, { id: 'mobile', label: 'Phone|device', px: '390 px wide' }] as const;
type View = (typeof VIEWS)[number]['id'];

/** The page as it appeared at three screen sizes. Click for the whole page. */
export function Screens({ files, name }: { files: ShotFile[]; name: string }) {
  const tr = useTr();
  const [view, setView] = useState<View>('desktop');
  const [open, setOpen] = useState(false);
  const get = (label: string) => files.find((f) => f.label === label);
  const views = VIEWS.filter((v) => get(v.id));
  if (!views.length) return <div className="flex aspect-[16/10] items-center justify-center rounded-lg border border-line bg-coal px-6 text-center text-sm text-fg-3">{tr('No screenshots were taken because the page was not opened.')}</div>;
  const now = views.find((v) => v.id === view) ?? views[0]!;
  const shot = get(now.id)!;
  const full = get(`${now.id}-full`) ?? shot;
  const alt = tr('{0}, first screen at {1}', name, tr(now.px));
  return (
    <div className="min-w-0">
      <button type="button" onClick={() => setOpen(true)} aria-label={tr('Open the {0} screenshot', tr(now.label.toLowerCase()))} className="group flex aspect-[16/10] w-full items-center justify-center overflow-hidden rounded-lg border border-line bg-coal transition-colors hover:border-line-strong">
        {/* Plain frames: a hairline for the desktop, a dark edge for hand-held devices. */}
        <img key={shot.id} src={`/api/files/${shot.id}`} alt={alt} width={shot.width ?? undefined} height={shot.height ?? undefined}
          className={now.id === 'desktop' ? 'h-full w-full object-cover object-top' : `my-3 h-[calc(100%-1.5rem)] w-auto border-[5px] border-steel ${now.id === 'mobile' ? 'rounded-[18px]' : 'rounded-xl'}`} />
      </button>
      <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2">
        <Segmented label={tr('Screen size')} value={now.id} onChange={setView} items={views.map((v) => ({ id: v.id, label: tr(v.label) }))} />
        <button type="button" onClick={() => setOpen(true)} className="text-xs text-fg-2 hover:text-fg hover:underline">{full === shot ? tr('Enlarge') : tr('Open full page')}</button>
      </div>
      <Dialog open={open} onClose={() => setOpen(false)} title={tr('{0}, {1}', name, tr(now.label.toLowerCase()))} size="lg">
        <p className="mb-3 text-xs text-fg-3">
          {tr(now.px)}.{full !== shot && tr(' The first 6,000 px of the page. Sections that move while scrolling can appear empty in a still picture.')}{' '}
          <a href={`/api/files/${full.id}`} target="_blank" rel="noreferrer" className="text-fg-2 underline hover:text-fg">{tr('Open the image')}</a>
        </p>
        <img src={`/api/files/${full.id}`} alt={tr('{0}, whole page at {1}', name, tr(now.px))} width={full.width ?? undefined} height={full.height ?? undefined} className="mx-auto h-auto rounded border border-line" style={{ width: now.id === 'mobile' ? 390 : '100%', maxWidth: '100%' }} />
      </Dialog>
    </div>
  );
}
