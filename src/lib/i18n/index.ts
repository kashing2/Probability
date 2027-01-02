import { dayLabel, daysBetween, klDay } from '../dates';
import { ago, date, dateTime, money, place, STATE_NAMES, TZ } from '../format';
import { ZH } from './zh';

export const LOCALES = [{ id: 'en', label: 'English' }, { id: 'zh', label: '中文' }] as const;
export type Locale = (typeof LOCALES)[number]['id'];
export const LOCALE_COOKIE = 'locale';
export const HTML_LANG: Record<Locale, string> = { en: 'en', zh: 'zh-Hans' };
export const isLocale = (v: unknown): v is Locale => v === 'en' || v === 'zh';
/** What the person chose, or else what their browser asks for first. */
export const pickLocale = (cookie: string | undefined, accept: string | null | undefined): Locale => (isLocale(cookie) ? cookie : /^\s*zh\b/i.test(accept ?? '') ? 'zh' : 'en');

type Arg = string | number | boolean | null | undefined;
/** `Phone|device` and `Phone` are two entries with one English text, for words that need two translations. */
const plain = (s: string) => s.replace(/\|[a-z]+$/, '');
const show = (v: Arg) => (v == null || typeof v === 'boolean' ? '' : String(v));
export const fill = (s: string, args: readonly Arg[]) => (args.length ? s.replace(/\{(\d)\}/g, (_, k) => show(args[Number(k)])) : s);

/**
 * Findings, reasons and errors arrive from the server as finished English sentences, with the numbers already in them. They
 * are matched against the entries that have gaps, longest fixed text first, so stored records read in Chinese too.
 */
let patterns: { re: RegExp; order: number[]; zh: string }[] | null = null;
const fixed = (k: string) => k.replace(/\{\d\}/g, '');
function compile() {
  return Object.keys(ZH)
    // "Save {0}" would also catch a business called Save A Smile, so a single word is not enough to recognise a sentence.
    .filter((k) => /\{\d\}/.test(k) && (fixed(k).match(/[A-Za-z]{2,}/g)?.length ?? 0) >= 2 || /^\{\d\} [a-z]+$|^[A-Z][a-z]+: \{\d\}\.?$|^Checking \{\d\}|^Using \{/.test(k))
    .sort((a, b) => fixed(b).length - fixed(a).length)
    .map((k) => ({
      re: new RegExp(`^${k.split(/\{\d\}/).map((x) => x.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('(.*?)')}$`, 's'),
      order: [...k.matchAll(/\{(\d)\}/g)].map((m) => Number(m[1])), zh: ZH[k]!
    }));
}
let lower: Map<string, string> | null = null;
const exact = (s: string) => ZH[s] ?? (lower ??= new Map(Object.entries(ZH).map(([k, v]) => [k.toLowerCase(), v]))).get(s.toLowerCase());
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
/** A date written by the server, such as "31 Dec 2026". */
const day = (s: string) => {
  const m = /^(\d{1,2}) ([A-Z][a-z]{2})[a-z]*(?: (\d{4}))?$/.exec(s);
  const month = m ? MONTHS.indexOf(m[2]!) + 1 : 0;
  return month ? `${m![3] ? `${m![3]}年` : ''}${month}月${m![1]}日` : undefined;
};
/** "Dental clinics, Penang": only when every part is known, so that names are left alone. */
function list(s: string) {
  const xs = s.split(', ');
  return xs.length > 1 && xs.every((x) => exact(x) !== undefined) ? xs.map((x) => exact(x)).join('、') : undefined;
}
function pattern(s: string): string | undefined {
  for (const p of (patterns ??= compile())) {
    const m = p.re.exec(s);
    if (!m) continue;
    const args: string[] = [];
    // A gap can hold a phrase of its own: "28 links", or a whole sentence.
    p.order.forEach((k, i) => { const x = m[i + 1]!; args[k] = exact(x) ?? day(x) ?? list(x) ?? (/^\d+ [a-z]|[a-z)]\.$/.test(x) ? zh(x) : x); });
    return fill(p.zh, args);
  }
}
/** Several sentences in one string, each of which has an entry. */
function sentences(s: string) {
  const xs = s.trim().split(/(?<=[.!?]) (?=[A-Z0-9"“])/);
  if (xs.length < 2) return;
  const out = xs.map(zh);
  return out.some((x, i) => x !== xs[i]) ? out.join('') : undefined;
}
const memo = new Map<string, string>();
function zh(s: string): string {
  const hit = exact(s) ?? memo.get(s);
  if (hit !== undefined) return hit;
  if (!/[A-Za-z]{2}/.test(s)) return s;
  const out = list(s) ?? pattern(s) ?? sentences(s) ?? plain(s);
  if (memo.size > 2000) memo.clear();
  memo.set(s, out);
  return out;
}

export interface Tr {
  /** The English text is the key. `{0}` marks a gap. Text without a translation is shown in English rather than hidden. */
  (text: string | number | null | undefined, ...args: Arg[]): string;
  locale: Locale;
  /** Several phrases in one list. */
  list: (xs: readonly (string | null | undefined)[]) => string;
  money: typeof money;
  moneyRange: (a: number | null | undefined, b: number | null | undefined, currency?: string) => string;
  date: typeof date;
  dateTime: typeof dateTime;
  ago: typeof ago;
  place: typeof place;
  stateName: (code: string | null | undefined) => string | null;
  dayLabel: typeof dayLabel;
  relativeDay: (d: string | Date, now?: string | Date) => string;
}

function build(locale: Locale): Tr {
  const on = locale === 'zh';
  const tr = ((text, ...args) => {
    if (text == null) return '';
    const s = String(text);
    return on ? (args.length ? fill(exact(s) ?? plain(s), args) : zh(s)) : fill(plain(s), args);
  }) as Tr;
  const day = (d: string | Date, o: Intl.DateTimeFormatOptions) => new Date(d).toLocaleString('zh-CN', o);
  tr.locale = locale;
  tr.list = (xs) => xs.filter(Boolean).map((x) => tr(x)).join(on ? '、' : ', ');
  tr.money = (n, c) => (n == null ? tr('n/a') : money(n, c));
  tr.moneyRange = (a, b, c) => (a == null || b == null ? tr('n/a') : on ? `${money(a, c)} 至 ${money(b, c)}` : `${money(a, c)} to ${money(b, c)}`);
  tr.date = (d, tz = TZ) => (on ? (d ? day(d, { year: 'numeric', month: 'long', day: 'numeric', timeZone: tz }) : '从未') : date(d, tz));
  tr.dateTime = (d, tz = TZ) => (on ? (d ? day(d, { month: 'long', day: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false, timeZone: tz }) : '从未') : dateTime(d, tz));
  tr.ago = (d, now) => {
    const s = ago(d, now);
    if (!on) return s;
    if (s === 'never' || s === 'just now') return s === 'never' ? '从未' : '刚刚';
    const m = /^(in )?(\d+) (min|h|d|mo)/.exec(s)!;
    return `${m[2]} ${{ min: '分钟', h: '小时', d: '天', mo: '个月' }[m[3] as 'min']}${m[1] ? '后' : '前'}`;
  };
  tr.stateName = (code) => (code ? tr(STATE_NAMES[code] ?? code) : null);
  tr.place = (b) => {
    const s = place(b);
    return on ? s.split(', ').map((x) => tr(x)).join('，') : s;
  };
  tr.dayLabel = (d, o) => (on ? new Date(`${d}T00:00:00+08:00`).toLocaleDateString('zh-CN', { ...(o ?? { weekday: 'short', day: 'numeric', month: 'short' }), timeZone: TZ }) : dayLabel(d, o));
  tr.relativeDay = (d, now = new Date()) => {
    const n = daysBetween(now, d);
    return n === 0 ? tr('Today') : n === 1 ? tr('Tomorrow') : n === -1 ? tr('Yesterday') : n < 0 ? tr('{0} days ago', -n) : n < 7 ? tr('In {0} days', n) : tr.dayLabel(klDay(d));
  };
  return tr;
}
const TR: Record<Locale, Tr> = { en: build('en'), zh: build('zh') };
export const translator = (locale: Locale) => TR[locale];
