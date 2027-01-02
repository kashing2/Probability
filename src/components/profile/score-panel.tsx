'use client';
import { useState } from 'react';
import type { ScoreBreakdown } from '@/lib/intel';
import { scoreBand } from '@/lib/stages';
import { Score } from '../lead';
import { cx, Panel } from '../ui';
import { useTr } from '../i18n';

/** Shows how the score was put together: every factor, its weight, what it earned and why. */
export function ScorePanel({ breakdown }: { breakdown: ScoreBreakdown | null | undefined }) {
  const tr = useTr();
  const [all, setAll] = useState(false);
  if (!breakdown) return <Panel title={tr('Opportunity score')}><p className="text-sm text-fg-3">{tr('Not scored yet.')}</p></Panel>;
  const active = breakdown.factors.filter((f) => f.applicable && f.weight > 0).sort((a, b) => b.points - a.points);
  const total = active.reduce((s, f) => s + f.weight, 0) || 1;
  const left = breakdown.factors.filter((f) => !f.applicable || !f.weight);
  return (
    <Panel title={tr('Opportunity score')}>
      <div className="flex flex-wrap items-end justify-between gap-x-6 gap-y-2">
        <div>
          <Score value={breakdown.score} confidence={breakdown.confidence} size="lg" />
          <p className="mt-2 text-sm font-medium">{tr(scoreBand(breakdown.score).label)}</p>
        </div>
        <div className="text-right">
          <p className="tnum text-xl font-semibold">{breakdown.confidence}%</p>
          <p className="text-xs text-fg-3">{tr('evidence confidence')}</p>
        </div>
      </div>
      <table className="mt-4 w-full border-collapse text-sm">
        <caption className="sr-only">{tr('Factors that make up the score')}</caption>
        <thead className="sr-only"><tr><th scope="col">{tr('Factor')}</th><th scope="col">{tr('Share earned')}</th><th scope="col">{tr('Points')}</th></tr></thead>
        <tbody>
          {active.map((f) => {
            const max = (f.weight / total) * 100;
            return (
              <tr key={f.id} className="border-t border-line align-top">
                <th scope="row" className="py-2 pr-3 text-left font-normal">
                  <span className="block text-fg">{tr(f.label)}</span>
                  <span className="block text-xs text-fg-3">{tr(f.reason)}</span>
                </th>
                <td className="w-24 py-2 pt-3.5" aria-hidden>
                  <span className="block h-1.5 rounded-full bg-steel" style={{ width: `${Math.max(10, Math.min(100, max * 4))}%` }}>
                    <span className={cx('block h-full rounded-full', f.value === null ? 'bg-transparent' : 'bg-fg-2')} style={{ width: `${(f.value ?? 0) * 100}%` }} />
                  </span>
                </td>
                <td className="tnum w-20 whitespace-nowrap py-2 text-right text-xs">{f.value === null ? <span className="text-fg-3">{tr('no evidence')}</span> : <><span className="text-fg">{f.points.toFixed(1)}</span><span className="text-fg-3">{tr('of {0}', max.toFixed(1))}</span></>}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
      {!!left.length && (<>
          <button type="button" aria-expanded={all} onClick={() => setAll((x) => !x)} className="mt-2 text-xs text-fg-3 hover:text-fg">{tr('{0} {1} factor{2} that did not apply', all ? tr('Hide') : tr('Show'), left.length, left.length === 1 ? '' : 's')}</button>
          {all && <ul className="mt-2 flex flex-col gap-1 text-xs text-fg-3">{left.map((f) => <li key={f.id}><span className="text-fg-2">{tr(f.label)}:</span> {f.weight ? tr(f.reason) : tr('Weight set to 0 in Settings.')}</li>)}</ul>}
        </>)}
      <p className="mt-3 border-t border-line pt-3 text-xs text-fg-3">{tr('The score ranks evidence of a need we can help with. It is not a chance of purchase. Weights can be changed in Settings.')}</p>
    </Panel>
  );
}
