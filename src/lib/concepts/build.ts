import { directionById, suggestedDirection } from './directions';
import { modeFor, packFor } from './packs';
import type { ConceptContent, ConceptFacts, DirectionId, Lang } from './schema';
import { ems } from './render/base';
import { MODE_TEXT } from './strings';

const FORMS = /[\s,]*(\(?m\)?[\s.]*)?\b(sdn\.?\s*bhd|sendirian berhad|berhad|bhd|plt|llp|enterprise|ent|trading)\b\.?/gi;
/**
 * A masthead-length version of a listed name: without company form, bracketed remarks or a tagline after a dash.
 * Names written in two scripts use the part that matches the page language. Nothing is added or translated.
 */
export function shortName(name: string, lang: Lang): string {
  let s = name.replace(/\s+/g, ' ').trim();
  const cut = (t: string, r: RegExp) => { const u = t.replace(r, ' ').replace(/\s+/g, ' ').trim(); return u.length > 2 ? u : t; };
  s = cut(s, /[(（【[][^)）】\]]*[)）】\]]?/g);
  s = cut(s, /\s[-–—|/:]\s.*$/);
  const han = (s.match(/[\u3400-\u9fff·&]{2,}/g) ?? []).sort((a, b) => b.length - a.length)[0] ?? '';
  const latin = s.replace(/[\u2e80-\uffef]+/g, ' ').replace(/\s+/g, ' ').replace(/^[\s\-–|/&]+|[\s\-–|/&]+$/g, '').trim();
  if (han && latin.length > 2) s = lang === 'zh' ? han : latin;
  s = cut(s, FORMS);
  // Listings in capitals are hard to set. Short words stay as they are, since they are often initials.
  if (s.length > 10 && s === s.toUpperCase() && /[A-Z]/.test(s)) s = s.replace(/[A-Z']{4,}/g, (w) => w[0] + w.slice(1).toLowerCase()).replace(/\b(DAN|AND|THE|OF|DI)\b/g, (w) => w.toLowerCase()).replace(/\b(SRI|BIN|TOK|PAK)\b/g, (w) => w[0] + w.slice(1).toLowerCase());
  while (ems(s) > 24 && s.includes(' ')) s = s.slice(0, s.lastIndexOf(' '));
  return s.replace(/([\s,&@\-–]+|\s(dan|and|the|of|di|sri))+$/i, '').slice(0, 60) || name.slice(0, 60);
}

const WORDS: Record<Lang, { services: string; more: string; contact: string; story: string }> = {
  en: { services: 'What we can help with', more: 'See what we do', contact: 'Where to find us', story: '[[Owner to add: how the business began, who runs it and what regulars come back for.]]' },
  zh: { services: '我们能帮您什么', more: '看看我们做什么', contact: '怎样找到我们', story: '[[待店主补充：生意怎样开始、由谁打理、熟客为什么常回来。]]' },
  ms: { services: 'Apa yang kami boleh bantu', more: 'Lihat perkhidmatan', contact: 'Cari kami di sini', story: '[[Pemilik akan menambah: bagaimana perniagaan bermula, siapa yang menguruskannya dan kenapa pelanggan kembali.]]' }
};
/** Trades where "what we can help with" would sound wrong. */
const TITLES: Partial<Record<string, Record<Lang, [title: string, more: string]>>> = {
  restaurant: { en: ['On the menu', 'See the menu'], zh: ['今天吃什么', '看看菜单'], ms: ['Dalam menu', 'Lihat menu'] },
  cafe: { en: ['From the counter', 'See what is baked'], zh: ['柜台上有什么', '看看今天的'], ms: ['Dari kaunter', 'Lihat pilihan'] },
  hotel: { en: ['Rooms and more', 'See the rooms'], zh: ['房间与其他', '看看房间'], ms: ['Bilik dan lain-lain', 'Lihat bilik'] },
  grocery: { en: ['In the shop', 'See the range'], zh: ['店里有什么', '看看商品'], ms: ['Di dalam kedai', 'Lihat barangan'] },
  cardealer: { en: ['At the showroom', 'See what is here'], zh: ['展厅里有什么', '看看车辆'], ms: ['Di bilik pameran', 'Lihat kereta'] },
  fashion: { en: ['On the rails', 'See the range'], zh: ['衣架上有什么', '看看款式'], ms: ['Di rak kami', 'Lihat pilihan'] },
  furniture: { en: ['In the showroom', 'See the range'], zh: ['展厅里有什么', '看看家具'], ms: ['Di bilik pameran', 'Lihat pilihan'] },
  gifts: { en: ['On the shelves', 'See the range'], zh: ['架上有什么', '看看选择'], ms: ['Di rak kami', 'Lihat pilihan'] },
  hardware: { en: ['In stock and on order', 'See the range'], zh: ['现货与订购', '看看货品'], ms: ['Stok dan tempahan', 'Lihat barangan'] },
  childcare: { en: ['A place for every age', 'See the classes'], zh: ['每个年龄都有位置', '看看班级'], ms: ['Tempat untuk setiap umur', 'Lihat kelas'] },
  education: { en: ['What we teach', 'See the classes'], zh: ['我们教什么', '看看课程'], ms: ['Apa yang kami ajar', 'Lihat kelas'] },
  entertainment: { en: ['Ways to spend an evening', 'See the options'], zh: ['今晚可以这样玩', '看看选择'], ms: ['Cara meluangkan malam', 'Lihat pilihan'] },
  fitness: { en: ['Ways to train', 'See the classes'], zh: ['怎样练', '看看课程'], ms: ['Cara berlatih', 'Lihat kelas'] }
};

/** The rules engine: trade wording plus the short name. It states nothing about the business that is not in the record. */
export function buildContent(f: Pick<ConceptFacts, 'id' | 'name' | 'industry'>, lang: Lang, direction: DirectionId = suggestedDirection(f.industry)): ConceptContent {
  const pack = packFor(f.industry, lang);
  const mode = modeFor(f.industry);
  const m = MODE_TEXT[lang][mode];
  const w = WORDS[lang];
  const [title, more] = TITLES[f.industry ?? '']?.[lang] ?? [w.services, w.more];
  return {
    v: 1,
    brand: shortName(f.name, lang),
    art: f.industry ?? 'professional',
    palette: directionById[direction].palettes[paletteIndex(f.id)]!.id,
    mode,
    order: ['services', 'about', 'steps', 'booking'],
    hero: { title: pack.title, text: pack.text, cta: m.cta, more },
    services: { title, items: pack.items.map(([name, text]) => ({ name, text })) },
    about: { title: pack.about, text: pack.aboutText, story: w.story },
    steps: { title: m.stepsTitle, items: m.steps.map(([name, text]) => ({ name, text })) },
    booking: { title: m.title, text: m.text, button: m.button },
    contact: { title: w.contact }
  };
}
/** Neighbouring businesses in the same trade should not all get the same colours. */
const paletteIndex = (id: string) => [...id].reduce((n, c) => (n * 31 + c.charCodeAt(0)) >>> 0, 7) % 4;
