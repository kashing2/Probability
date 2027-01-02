import { Fragment, type ReactNode } from 'react';
import { translator, type Locale, type Tr } from '.';

/** `tr.rich` takes elements in the gaps, for sentences with a link or a bold part inside. */
export type RichTr = Tr & { rich: (text: string, ...parts: ReactNode[]) => ReactNode };
function build(locale: Locale): RichTr {
  const base = translator(locale);
  const t = Object.assign((...a: Parameters<Tr>) => base(...a), base) as RichTr;
  t.rich = (text, ...parts) => base(text).split(/\{(\d)\}/).map((x, k) => <Fragment key={k}>{k % 2 ? parts[Number(x)] : x}</Fragment>);
  return t;
}
const RICH: Record<Locale, RichTr> = { en: build('en'), zh: build('zh') };
export const richTranslator = (locale: Locale) => RICH[locale];
