'use client';
import Link from 'next/link';
import { hostLabel } from '../analysis/shared';
import { buttonClass, cx } from '../ui';
import { DEVICE_LABEL, WIDTHS, type Device } from './preview';
import { previewUrl, SANDBOX, useWidth, type Detail } from './shared';
import { useTr } from '../i18n';

/** The website as it was when tested, next to the concept. Without a tested website it says what is known instead. */
export function Compare({ data, version, device }: { data: Detail; version: string; device: Device }) {
  const tr = useTr();
  const { site, business: b } = data;
  const [ref, width] = useWidth<HTMLDivElement>();
  const shot = site?.files.find((f) => f.label === `${device}-full`) ?? site?.files.find((f) => f.label === device);
  const w = WIDTHS[device];
  const scale = width ? width / w : 0;
  const frame = cx('relative min-h-0 overflow-hidden rounded-lg border border-line bg-coal', device === 'desktop' ? 'max-lg:aspect-[16/11] lg:flex-1' : 'h-[34rem] lg:h-auto lg:flex-1');
  return (
    <div className="grid min-h-0 flex-1 gap-4 md:grid-cols-2">
      <figure className="flex min-h-0 min-w-0 flex-col gap-2">
        <figcaption className="flex flex-wrap justify-between gap-x-3 text-xs text-fg-3"><span className="font-medium text-fg-2">{tr('Today')}</span>{site && <span>{tr('{0}, tested {1}', hostLabel(site.url), tr.date(site.finished_at))}</span>}</figcaption>
        {shot ? (<div tabIndex={0} role="group" aria-label={tr('Current website, scrollable')} className={cx(frame, '!overflow-y-auto')}><img src={`/api/files/${shot.id}`} alt={tr('{0}, current website at {1} width', b.name, tr(DEVICE_LABEL[device]))} width={shot.width ?? undefined} height={shot.height ?? undefined} className="h-auto w-full" /></div>) : (<div className={cx(frame, 'flex flex-col items-center justify-center gap-3 px-6 py-10 text-center')}>
            <p className="max-w-xs text-sm text-fg-2">
              {site ? tr('The last test has no {0} picture.', tr(DEVICE_LABEL[device])) : b.website_status === 'not_found' ? tr('A search{0} found no website, so there is nothing to compare.', b.website_checked_at ? tr(' on {0}', tr.date(b.website_checked_at)) : '') : b.website_url ? tr('The current website has not been tested, so there is no picture of it yet.') : tr('No website is listed, and no search has confirmed that there is none.')}
            </p>
            {!site && b.website_status !== 'not_found' && <Link href={`/leads/${b.id}?tab=website`} className={buttonClass('secondary', 'sm')}>{b.website_url ? tr('Test the website') : tr('Look for a website')}</Link>}
          </div>)}
      </figure>
      <figure className="flex min-h-0 min-w-0 flex-col gap-2">
        <figcaption className="text-xs font-medium text-fg-2">{tr('Concept')}</figcaption>
        <div ref={ref} className={frame}>
          {scale > 0 && <iframe key={version} src={previewUrl(data.concept.id, version)} title={tr('Concept')} sandbox={SANDBOX} className="absolute left-0 top-0 origin-top-left border-0" style={{ width: w, height: `${100 / scale}%`, transform: `scale(${scale})` }} />}
        </div>
      </figure>
    </div>
  );
}
