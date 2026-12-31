import { directionById, paletteOf } from '../directions';
import type { ConceptContent, ConceptFacts, DirectionId, Lang } from '../schema';
import { baseCss, context, esc, proposalLabel, script, type Layout } from './base';
import { billboard } from './billboard';
import { clear } from './clear';
import { folio } from './folio';
import { kakilima } from './kakilima';
import { nocturne } from './nocturne';
import { workshop } from './workshop';

const LAYOUTS: Record<DirectionId, Layout> = { folio, billboard, clear, nocturne, kakilima, workshop };

export interface RenderOptions {
  direction: DirectionId;
  language: Lang;
  /** Organisation named in the label. */
  org: string;
  facts: ConceptFacts;
  /** preview: inside the editor. public: shared link. export: a file someone downloads. */
  mode: 'preview' | 'public' | 'export';
  /** @font-face rules with embedded fonts, from the server. Without them the page uses fonts on the device. */
  fontCss?: string;
}

/** One self-contained page. It loads nothing, sends nothing and always says that it is a proposal. */
export function renderConcept(content: ConceptContent, o: RenderOptions): string {
  const dir = directionById[o.direction];
  const x = context(content, o.facts, { lang: o.language, dir, pal: paletteOf(o.direction, content.palette), org: o.org });
  const l = LAYOUTS[o.direction];
  const css = (o.fontCss ?? '') + baseCss(x) + l.css(x);
  const label = esc(proposalLabel(x)) + (o.facts.isSample ? ` ${esc(x.s.sample)}` : '');
  return `<!doctype html><html lang="${x.s.locale}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow"><meta name="referrer" content="no-referrer"><title>${esc(content.brand)} | ${esc(x.s.drawing)}</title><style>${css}</style></head><body class="dir-${o.direction}"><a class="skip" href="#main">${esc(x.s.skip)}</a>${l.header(x)}<main id="main">${l.hero(x)}${content.order.map((id) => l.sections[id](x)).join('')}</main>${l.contact(x)}<aside class="label" aria-label="${esc(x.s.drawing)}">${label}</aside><script>${script(o.mode === 'preview')}</script></body></html>`;
}
