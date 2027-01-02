'use client';
import type { ReactNode } from 'react';
import { Wordmark } from './brand';
import dots from './malaysia-dots.json';
import { LanguageSwitch, useTr } from './i18n';

/** Each dot is a 10 km square of Malaysia with listed businesses, taken from the open dataset the product searches. */
function MalaysiaDots() {
  const tr = useTr();
  return (
    <svg viewBox="-2 -1 226 78" className="w-full" role="img" aria-label={tr('Map of Malaysia drawn from business listings')}>
      {(dots as [number, number, number][]).map(([x, y, w]) => (
        <circle key={`${x}:${y}`} cx={x} cy={y} r={0.16 + w * 0.048} fill={w > 7.5 ? '#c9a6ff' : w > 5.5 ? '#8b2cff' : '#4a3a66'} />
      ))}
    </svg>
  );
}

export function AuthFrame({ title, note, children }: { title: string; note?: ReactNode; children: ReactNode }) {
  const tr = useTr();
  return (
    <div className="grid min-h-dvh lg:grid-cols-[minmax(24rem,30rem)_1fr]">
      <main className="flex flex-col border-line bg-coal px-6 py-8 sm:px-12 lg:border-r">
        <Wordmark />
        <div className="my-auto w-full max-w-sm py-10 max-lg:mx-auto">
          <h1 className="text-2xl leading-8">{title}</h1>
          {note && <p className="mt-1.5 text-sm text-fg-3">{note}</p>}
          <div className="mt-7">{children}</div>
        </div>
        <div className="flex items-center justify-between gap-4 text-xs text-fg-3"><p>{tr('by KODE Studio')}</p><LanguageSwitch /></div>
      </main>
      <div className="hidden flex-col justify-center gap-10 px-10 lg:flex xl:px-16">
        <MalaysiaDots />
        <p className="max-w-md text-lg leading-7 text-fg-2">{tr('Find the businesses that need a better website, see the evidence, and start the right conversation.')}</p>
      </div>
    </div>
  );
}
