'use client';
import { scoreBand, stageById, WEBSITE_STATUS, type StageId, type WebsiteStatus } from '@/lib/stages';
import { Badge, cx } from './ui';
import { useTr } from './i18n';

/** Score as a number and ten ticks, so a column of them can be scanned. Dim ticks follow confidence. */
export function Score({ value, confidence, size = 'sm' }: { value: number | null; confidence?: number | null; size?: 'sm' | 'lg' }) {
  const tr = useTr();
  if (value === null) return <span className="text-xs text-fg-3">{tr('Not scored')}</span>;
  const band = scoreBand(value);
  const lit = Math.round(value / 10);
  const title = tr('Opportunity {0} of 100, {1}{2}', value, tr(band.label), confidence != null ? tr('. Evidence confidence {0}%', confidence) : '');
  return (
    <span className={cx('inline-flex items-center', size === 'lg' ? 'gap-3' : 'gap-2')} title={title} aria-label={title} role="img">
      <span className={cx('tnum font-semibold', size === 'lg' ? 'text-3xl leading-none' : 'w-6 text-right text-sm')} style={{ color: band.color }}>{value}</span>
      <span className="flex gap-[2px]" style={{ opacity: confidence == null ? 1 : 0.45 + (confidence / 100) * 0.55 }}>
        {Array.from({ length: 10 }, (_, k) => (
          <span key={k} className={size === 'lg' ? 'h-5 w-1 rounded-[1px]' : 'h-2.5 w-[3px] rounded-[1px]'} style={{ background: k < lit ? band.color : '#2b2b33' }} />
        ))}
      </span>
    </span>
  );
}
export const StageBadge = ({ stage }: { stage: StageId }) => {
  const tr = useTr();
  return <Badge color={stageById[stage].color}>{tr(stageById[stage].label)}</Badge>;
};
export const SiteBadge = ({ status, listed }: { status: WebsiteStatus; listed?: boolean }) => {
  const tr = useTr();
  return (
  <Badge color={WEBSITE_STATUS[status].color}>{status === 'unknown' ? (listed === false ? tr('None listed, unconfirmed') : tr('Not checked')) : tr(WEBSITE_STATUS[status].label)}</Badge>
);
};
export const SampleBadge = () => {
  const tr = useTr();
  return <Badge className="border border-[#4d3a14] bg-[#2a2110] text-[#e6c37a]" title={tr('Invented for demonstration. Not a real business.')}>{tr('Sample data')}</Badge>;
};
