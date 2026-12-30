import { INDUSTRIES, TRADES } from './taxonomy';

/**
 * Turns a sentence in English, Bahasa Melayu or Simplified Chinese into search criteria.
 * Rules, not a model: the same sentence always gives the same search, it costs nothing and every step can be shown.
 */
export type Presence = 'any' | 'none_listed' | 'social_only' | 'website';
export type Need = 'booking' | 'ecommerce' | 'app' | 'system' | 'ai' | 'redesign' | 'mobile';

export interface PlaceRef {
  id: string;
  name: string;
  subtype: string;
  state: string | null;
}
export interface Criteria {
  text: string;
  country: string;
  industries: string[];
  /** Narrower trades within those industries, when the words were specific. */
  trades: string[];
  place: PlaceRef | null;
  presence: Presence;
  need: Need | null;
  /** Words to match in the business name. */
  keyword: string;
  contactable: boolean;
  includeChains: boolean;
}
export interface Parsed {
  language: 'en' | 'ms' | 'zh';
  industries: string[];
  trades: string[];
  presence: Presence;
  need: Need | null;
  contactable: boolean;
  wholeCountry: boolean;
  /** Text with recognised phrases removed. Place names are looked up in here. */
  rest: string;
}

const norm = (s: string) => s.normalize('NFKC').toLowerCase().replace(/[’‘]/g, "'");
const CJK = /[\u3400-\u9fff]/;
/** Matches a phrase on word boundaries for Latin text, anywhere for Chinese, which has no spaces. */
const phrase = (w: string) => {
  const e = norm(w).replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/\s+/g, '\\s+');
  return CJK.test(w) ? new RegExp(e, 'g') : new RegExp(`(?<![\\p{L}\\p{N}])${e}(?![\\p{L}\\p{N}])`, 'gu');
};

const PRESENCE: [Presence, RegExp][] = [
  ['social_only', /(rely|relies|relying|depend|depends|depending)\s+(entirely|only|solely|completely|heavily|mostly)?\s*on\s+(social media|facebook|instagram)|only\s+(on|have|has|use|using)\s+(a\s+)?(social media|facebook|instagram)(\s+page)?|(social media|facebook|instagram)\s+only|(hanya|cuma)\s+(guna|menggunakan|ada|di|bergantung (pada|kepada))\s+(media sosial|facebook|instagram)|bergantung\s+(sepenuhnya|hanya)?\s*(pada|kepada)\s+(media sosial|facebook)|(只|仅|完全|全靠|单靠)(靠|有|用|使用|依赖|依靠)?.{0,4}(社交媒体|社媒|脸书|面子书|facebook)|依赖社交媒体/giu],
  ['none_listed', /(without|with no|no|have no|has no|lacking|lack|missing|don't have|dont have|do not have|doesn't have|does not have)\s+(a\s+|an\s+|any\s+|their own\s+)?(official\s+)?(websites?|web\s?sites?|web\s?pages?)|(tanpa|tiada|tak ada|tidak ada|belum ada|xde|takde|tidak mempunyai|tiada)\s+(laman\s?(web|sesawang)|website|web)(\s+(sendiri|rasmi))?|(没有|沒有|没|无|未有|缺少|还没有|尚未有)(自己的|官方|正式)?(网站|網站|官网|官網|网页)/giu]
];
const NEEDS: [Need, RegExp, Presence?][] = [
  ['redesign', /(outdated|old|ugly|dated|poor|bad|slow|broken|old-fashioned)[\s-]*(looking\s+)?(websites?|web\s?sites?|sites?)|website(s)?\s+(that\s+)?(is|are|look|looks)\s+(outdated|old|dated|slow)|(laman web|website)\s+(yang\s+)?(lama|usang|ketinggalan zaman|lapuk|perlahan|teruk)|(过时|陈旧|老旧|旧|落后|很慢|过期)的?(网站|官网)|(网站|官网)(过时|陈旧|老旧|很旧|太旧|落后)/giu, 'website'],
  ['mobile', /not\s+mobile[\s-]*(friendly|responsive)|(poor|bad|no)\s+mobile\s+(experience|site|website)|tidak mesra (mudah alih|telefon)|(手机版?|移动端)(体验)?(差|不好|不友好)|不支持手机/giu, 'website'],
  ['booking', /(could|can|would|may|might)?\s*(benefit|gain)\s+from\s+(an?\s+)?(online\s+)?(reservations?|bookings?|appointments?)(\s+system)?|(need|needs|want|wants|require|requires|without|no|suitable for)\s+(an?\s+)?(online\s+)?(reservations?|bookings?|appointments?)(\s+systems?)?|online\s+(reservations?|bookings?|appointments?)|booking systems?|(perlu|memerlukan|perlukan|sesuai untuk|tiada|tanpa)?\s*(sistem\s+)?(tempahan|temu janji)(\s+(dalam talian|online|atas talian))?|(需要|适合|没有|缺少)?(在线|网上|线上)?(预约|预订|订位|订座)(系统)?/giu],
  ['ecommerce', /(need|needs|without|no|could use|suitable for|benefit from)\s+(an?\s+)?(e-?commerce|online (store|shop|ordering))|e-?commerce|online\s+(store|shop|ordering)|(kedai|jualan)\s+(dalam talian|online)|(需要|没有|适合)?(网店|电商|线上商店|网上商店|在线购物)/giu],
  ['ai', /(need|needs|could use|benefit from|suitable for)\s+(an?\s+)?(ai|chatbots?|automation)|(perlu|sesuai untuk)\s+(ai|automasi)|(需要|适合)(ai|人工智能|自动化)/giu],
  ['app', /(need|needs|could use|benefit from|without|suitable for)\s+(an?\s+)?(mobile\s+)?apps?(?!\w)|(perlu|tiada)\s+aplikasi|(需要|没有|适合)(手机)?(app|应用)/giu],
  ['system', /(need|needs|could use|benefit from)\s+(an?\s+)?((business\s+)?management\s+)?systems?|perlu\s+sistem|需要(管理)?系统/giu]
];
const CONTACT = /\b(with|have|has)\s+(a\s+)?(phone|contact|phone numbers?|whatsapp|email)\b|\b(ada|dengan)\s+(nombor\s+)?(telefon|whatsapp)\b|有(电话|联系方式)/giu;
const COUNTRY = /\b(in|across|around|throughout|di|seluruh)?\s*malaysia\b|(全|在)?(马来西亚|大马|全马)/giu;
const FILLER = /\b(find|show|search|list|get|give|look|looking|for|me|please|all|any|some|the|a|an|that|which|who|with|businesses|business|companies|company|shops?|stores?|services|and|or|of|to|their|on|customer|customers|acquisition|new|local|small|online|could|need|needs|want|cari|carikan|tunjukkan|senaraikan|senarai|sila|semua|syarikat|perniagaan|bisnes|yang|untuk|saya|dan|kedai|ada)\b|(帮我|请|找出|寻找|查找|找|搜索|列出|显示|所有|一些|的|公司|商家|企业|店家|店铺|生意|并且|和|家|给我|我要|需要|可以|来获取|获客|客户)/giu;

const MS_HINT = /\b(cari|di|yang|tanpa|tiada|dengan|klinik|kedai|syarikat|laman|sesawang|restoran|dekat|sekitar|bengkel|untuk|perniagaan)\b/i;

const INDEX: { id: string; word: string; trade?: string }[] = [
  ...TRADES.flatMap((x) => x.words.map((word) => ({ id: x.industry, word, trade: x.id }))),
  ...INDUSTRIES.flatMap((x) => [...new Set([...x.words, x.label.en, x.label.ms, x.label.zh])].map((word) => ({ id: x.id, word })))
].sort((a, b) => b.word.length - a.word.length);

export function parseQuery(text: string): Parsed {
  let t = norm(text);
  const language = CJK.test(t) ? 'zh' : MS_HINT.test(t) ? 'ms' : 'en';
  const take = (re: RegExp) => {
    re.lastIndex = 0;
    const hit = re.test(t);
    if (hit) t = t.replace(re, ' | ');
    return hit;
  };
  let presence: Presence = 'any';
  let need: Need | null = null;
  for (const [p, re] of PRESENCE) if (take(re) && presence === 'any') presence = p;
  for (const [n, re, p] of NEEDS)
    if (take(re)) {
      need ??= n;
      if (p && presence === 'any') presence = p;
    }
  const contactable = take(CONTACT);
  const wholeCountry = take(COUNTRY);
  const industries: string[] = [];
  const trades: string[] = [];
  const whole = new Set<string>();
  for (const { id, word, trade } of INDEX)
    if (take(phrase(word))) {
      if (!industries.includes(id)) industries.push(id);
      if (!trade) whole.add(id);
      else if (!trades.includes(trade)) trades.push(trade);
    }
  // "Salons and barbers" names the whole industry, so the narrower word must not limit it.
  const narrowed = trades.filter((x) => !whole.has(TRADES.find((t) => t.id === x)!.industry));
  return { language, industries, trades: narrowed, presence, need, contactable, wholeCountry, rest: t.replace(/\s+/g, ' ').trim() };
}

/** Candidate place names in reading order: up to four words, or 2 to 6 Chinese characters. */
export function placeCandidates(rest: string): string[] {
  const out = new Set<string>();
  for (const seg of rest.split(/[|,.;:!?，。、；：！？]+/)) {
    const words = seg.match(/[\p{L}\p{N}']+/gu) ?? [];
    const latin = words.filter((w) => !CJK.test(w));
    for (let n = Math.min(4, latin.length); n >= 1; n--) for (let k = 0; k + n <= latin.length; k++) out.add(latin.slice(k, k + n).join(' ').replace(/'/g, ' '));
    for (const w of words.filter((x) => CJK.test(x))) for (let n = Math.min(6, w.length); n >= 2; n--) for (let k = 0; k + n <= w.length; k++) out.add(w.slice(k, k + n));
  }
  return [...out].filter((x) => x.length > 1 && !STOP.has(x)).slice(0, 200);
}
/** Everyday words that are also the names of small places. */
const STOP = new Set('in di at on near dekat sekitar around within area kawasan bandar town city new old north south east west the and for with who that my me ada baru lama besar kecil utara selatan timur barat pusat'.split(' '));

/** What is left once places and filler are gone: used as a name search. */
export function leftover(rest: string, placeText: string | null): string {
  let t = rest;
  if (placeText) t = t.replace(phrase(placeText), ' ');
  t = t.replace(FILLER, ' ').replace(/(^|\s)(in|di|at|near|dekat|sekitar|around|within|area|kawasan)(?=\s|$)/g, ' ').replace(/在|附近|地区|[|,.;:!?，。、；：！？"“”]/g, ' ');
  return t.replace(/\s+/g, ' ').trim();
}

export const PRESENCE_LABEL: Record<Presence, string> = { any: 'Any web presence', none_listed: 'No website listed', social_only: 'Social media only', website: 'Website listed' };
export const NEED_LABEL: Record<Need, string> = { booking: 'Could use online booking', ecommerce: 'Could use an online store', app: 'Could use an app', system: 'Could use a system', ai: 'Could use automation', redesign: 'Outdated website', mobile: 'Weak on mobile' };
