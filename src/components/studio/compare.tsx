'use client';
import Link from 'next/link';
import { date } from '@/lib/format';
import { hostLabel } from '../analysis/shared';
import { buttonClass, cx } from '../ui';
import { DEVICE_LABEL, WIDTHS, type Device } from './preview';
import { previewUrl, SANDBOX, useWidth, type Detail } from './shared';

/** The website as it was when tested, next to the concept. Without a tested website it says what is known instead. */
export function Compare({ data, version, device }: { data: Detail; version: string; device: Device }) {
  const { site, business: b } = data;
  const [ref, width] = useWidth<HTMLDivElement>();
  const shot = site?.files.find((f) => f.label === `${device}-full`) ?? site?.files.find((f) => f.label === device);
  const w = WIDTHS[device];
  const scale = width ? width / w : 0;
  const frame = cx('relative min-h-0 overflow-hidden rounded-lg border border-line bg-coal', device === 'desktop' ? 'max-lg:aspect-[16/11] lg:flex-1' : 'h-[34rem] lg:h-auto lg:flex-1');
  return (
    <div className="grid min-h-0 flex-1 gap-4 md:grid-cols-2">
      <figure className="flex min-h-0 min-w-0 flex-col gap-2">
        <figcaption className="flex flex-wrap justify-between gap-x-3 text-xs text-fg-3"><span className="font-medium text-fg-2">Today</span>{site && <span>{hostLabel(site.url)}, tested {date(site.finished_at)}</span>}</figcaption>
        {shot ? (
          <div tabIndex={0} role="group" aria-label="Current website, scrollable" className={cx(frame, '!overflow-y-auto')}><img src={`/api/files/${shot.id}`} alt={`${b.name}, current website at ${DEVICE_LABEL[device]} width`} width={shot.width ?? undefined} height={shot.height ?? undefined} className="h-auto w-full" /></div>
        ) : (
          <div className={cx(frame, 'flex flex-col items-center justify-center gap-3 px-6 py-10 text-center')}>
            <p className="max-w-xs text-sm text-fg-2">
              {site ? `The last test has no ${DEVICE_LABEL[device]} picture.` : b.website_status === 'not_found' ? `A search${b.website_checked_at ? ` on ${date(b.website_checked_at)}` : ''} found no website, so there is nothing to compare.` : b.website_url ? 'The current website has not been tested, so there is no picture of it yet.' : 'No website is listed, and no search has confirmed that there is none.'}
            </p>
            {!site && b.website_status !== 'not_found' && <Link href={`/leads/${b.id}?tab=website`} className={buttonClass('secondary', 'sm')}>{b.website_url ? 'Test the website' : 'Look for a website'}</Link>}
          </div>
        )}
      </figure>
      <figure className="flex min-h-0 min-w-0 flex-col gap-2">
        <figcaption className="text-xs font-medium text-fg-2">Concept</figcaption>
        <div ref={ref} className={frame}>
          {scale > 0 && <iframe key={version} src={previewUrl(data.concept.id, version)} title="Concept" sandbox={SANDBOX} className="absolute left-0 top-0 origin-top-left border-0" style={{ width: w, height: `${100 / scale}%`, transform: `scale(${scale})` }} />}
        </div>
      </figure>
    </div>
  );
}
