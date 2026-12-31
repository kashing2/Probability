import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import subsetFont from 'subset-font';
import { directionById } from '@/lib/concepts/directions';
import type { DirectionId } from '@/lib/concepts/schema';

const DIR = path.join(process.cwd(), 'public', 'concept-fonts');
const CJK = /[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]/gu;
/** Characters the page's own script can write: weekday and month names. */
const ALWAYS = '一二三四五六日周月年星期上中下午早晚零〇，。、：';
const MAX_CACHED = 120;
const files = new Map<string, Promise<Buffer>>();
const subsets = new Map<string, Promise<string>>();

const load = (file: string) => {
  let f = files.get(file);
  if (!f) files.set(file, (f = readFile(path.join(DIR, `${file}.woff2`))));
  return f;
};
/** Chinese fonts are over a megabyte each. A page gets only the characters it shows, which brings that to about 40 KB. */
function subset(file: string, chars: string) {
  const key = `${file}:${createHash('sha1').update(chars).digest('base64')}`;
  let s = subsets.get(key);
  if (!s) {
    s = load(file).then((b) => subsetFont(b, chars, { targetFormat: 'woff2' })).then((b) => b.toString('base64'));
    s.catch(() => subsets.delete(key));
    if (subsets.size >= MAX_CACHED) subsets.delete(subsets.keys().next().value!);
  } else subsets.delete(key);
  subsets.set(key, s);
  return s;
}

/** Embedded @font-face rules for a direction. `text` is everything the page shows; Chinese fonts are added only when it needs them. */
export async function fontCss(direction: DirectionId, text: string): Promise<string> {
  const found = text.match(CJK);
  const chars = found ? [...new Set([...found, ...ALWAYS])].sort().join('') : '';
  const rules = await Promise.all(
    directionById[direction].faces.filter((f) => !f.cjk || chars).map(async (f) => {
      const data = f.cjk ? await subset(f.file, chars) : (await load(f.file)).toString('base64');
      return `@font-face{font-family:'${f.family}';font-weight:${f.weight};font-display:block;src:url(data:font/woff2;base64,${data}) format('woff2')}`;
    })
  );
  return rules.join('');
}
