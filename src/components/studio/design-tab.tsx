'use client';
import { ArrowDown, ArrowUp, Eye, EyeOff } from 'lucide-react';
import { useState } from 'react';
import { directionById, DIRECTIONS } from '@/lib/concepts/directions';
import { LANG_LABEL, LANGS, SECTIONS, type Lang, type SectionId } from '@/lib/concepts/schema';
import { Button, cx, Dialog, Field, IconButton, Select } from '../ui';
import type { Save } from './editor';
import { Thumb, trialUrl, type Detail } from './shared';
import { useTr } from '../i18n';

export const SECTION_LABEL: Record<SectionId, string> = { services: 'Services', about: 'About', steps: 'How it works', booking: 'Form' };

export function DesignTab({ concept: c, edited, write, save }: { concept: Detail['concept']; edited: boolean; write: boolean; save: Save }) {
  const tr = useTr();
  const [asking, setAsking] = useState<Lang | null>(null);
  const dir = directionById[c.direction];
  const palette = dir.palettes.find((p) => p.id === c.content.palette) ?? dir.palettes[0]!;
  const order = c.content.order;
  const setOrder = (o: SectionId[]) => save({ content: { ...c.content, order: o } });
  const move = (i: number, by: number) => { const o = [...order]; [o[i], o[i + by]] = [o[i + by]!, o[i]!]; setOrder(o); };
  const toLang = (l: Lang) => { setAsking(null); save({ language: l }, { now: true }); };
  return (
    <fieldset disabled={!write} className="flex min-w-0 flex-col gap-6">
      <div>
        <h2 className="mb-2.5 text-sm">{tr('Direction|design')}</h2>
        <div role="radiogroup" aria-label={tr('Direction|design')} className="grid grid-cols-2 gap-2">
          {DIRECTIONS.map((d) => (
            <label key={d.id} title={tr(d.summary)} className={cx('relative cursor-pointer overflow-hidden rounded-md border transition-colors has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-violet-hi', d.id === c.direction ? 'border-violet-hi' : 'border-line-strong hover:border-fg-3')}>
              <input type="radio" name="direction" className="sr-only" checked={d.id === c.direction} onChange={() => save({ direction: d.id }, { now: true })} />
              <Thumb src={trialUrl(c.business_id, d.id, c.language)} title={tr('{0} direction', tr(d.label))} />
              <span className={cx('block border-t border-line px-2 py-1.5 text-xs', d.id === c.direction ? 'text-fg' : 'text-fg-2')}>{tr(d.label)}</span>
            </label>
          ))}
        </div>
        <p className="mt-2 text-xs leading-5 text-fg-3">{tr(dir.summary)}</p>
      </div>
      <div>
        <h2 className="mb-2.5 text-sm">{tr('Colours')}</h2>
        <div role="radiogroup" aria-label={tr('Colours')} className="grid grid-cols-4 gap-2">
          {dir.palettes.map((p) => (
            <label key={p.id} className="relative cursor-pointer text-center">
              <input type="radio" name="palette" className="peer sr-only" checked={p.id === palette.id} onChange={() => save({ content: { ...c.content, palette: p.id } }, { now: true })} />
              <span className={cx('flex h-9 overflow-hidden rounded-md border-2 peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-violet-hi', p.id === palette.id ? 'border-violet-hi' : 'border-line-strong')}>
                {[p.bg, p.field, p.a, p.b, p.c].map((x, k) => <span key={k} className="flex-1" style={{ background: x }} />)}
              </span>
              <span className={cx('mt-1 block text-2xs', p.id === palette.id ? 'text-fg' : 'text-fg-3')}>{tr(p.label)}</span>
            </label>
          ))}
        </div>
      </div>
      <Field label={tr('Language')}>
        {(id) => <Select id={id} value={c.language} onChange={(e) => { const l = e.target.value as Lang; if (edited) setAsking(l); else toLang(l); }}>{LANGS.map((l) => <option key={l} value={l}>{tr(LANG_LABEL[l])}</option>)}</Select>}
      </Field>
      <div>
        <h2 className="mb-2 text-sm">{tr('Sections')}</h2>
        <ul className="divide-y divide-line rounded-md border border-line">
          {order.map((s, i) => (
            <li key={s} className="flex h-10 items-center gap-1 pl-3 pr-1 text-sm">
              <span className="flex-1">{tr(SECTION_LABEL[s])}</span>
              <IconButton label={tr('Move {0} up', tr(SECTION_LABEL[s]))} disabled={!i} onClick={() => move(i, -1)} className="size-7 [&_svg]:size-3.5"><ArrowUp /></IconButton>
              <IconButton label={tr('Move {0} down', tr(SECTION_LABEL[s]))} disabled={i === order.length - 1} onClick={() => move(i, 1)} className="size-7 [&_svg]:size-3.5"><ArrowDown /></IconButton>
              <IconButton label={tr('Hide {0}', tr(SECTION_LABEL[s]))} onClick={() => setOrder(order.filter((x) => x !== s))} className="size-7 [&_svg]:size-3.5"><Eye /></IconButton>
            </li>
          ))}
          {SECTIONS.filter((s) => !order.includes(s)).map((s) => (
            <li key={s} className="flex h-10 items-center gap-1 pl-3 pr-1 text-sm text-fg-3">
              <span className="flex-1">{tr('{0}, hidden', tr(SECTION_LABEL[s]))}</span>
              <IconButton label={tr('Show {0}', tr(SECTION_LABEL[s]))} onClick={() => setOrder([...order, s])} className="size-7 [&_svg]:size-3.5"><EyeOff /></IconButton>
            </li>
          ))}
        </ul>
        <p className="mt-2 text-xs text-fg-3">{tr('The opening screen and the contact details always stay.')}</p>
      </div>
      <Dialog open={!!asking} onClose={() => setAsking(null)} title={tr('Replace the text?')} size="sm" footer={<><Button onClick={() => setAsking(null)}>{tr('Keep the text')}</Button><Button variant="primary" onClick={() => asking && toLang(asking)}>{tr('Replace the text')}</Button></>}>
        <p className="text-sm text-fg-2">{tr('Your wording is not translated. The concept starts again from the suggested text in {0}. To keep this version, duplicate the concept first.', asking && tr(LANG_LABEL[asking]))}</p>
      </Dialog>
    </fieldset>
  );
}
