import { uncell } from './csv';
import { STATE_NAMES } from './format';
import { cleanEmail, cleanUrl, normalizeName, parsePhone, socialNetwork } from './normalize';
import { INDUSTRIES } from './taxonomy';

/** Fields a spreadsheet column can be mapped to, with the header wording people use in English, Malay and Chinese. */
export const IMPORT_FIELDS = [
  { id: 'name', label: 'Business name', words: 'name|business|business name|company|company name|shop|shop name|store|store name|outlet|clinic|title|nama|nama perniagaan|nama syarikat|nama kedai|syarikat|kedai|perniagaan|公司|公司名|公司名称|名称|店名|商家|商家名称|商户名称|企业名称|名字' },
  { id: 'trading_name', label: 'Trading name', words: 'trading name|trading as|brand|brand name|dba|nama dagangan|jenama|品牌|商号' },
  { id: 'industry', label: 'Industry', words: 'industry|sector|trade|category|type|business type|business category|industri|kategori|jenis|jenis perniagaan|sektor|行业|类别|分类|类型|业务类型' },
  { id: 'website_url', label: 'Website', words: 'website|web|url|site|web site|homepage|website url|link|laman web|tapak web|laman sesawang|网站|网址|官网|网页' },
  { id: 'phone', label: 'Phone', words: 'phone|phone number|phone no|tel|telephone|tel no|contact|contact number|contact no|mobile|mobile number|mobile no|hp|hp no|h/p|office phone|telefon|no telefon|nombor telefon|no tel|no hp|电话|电话号码|联系电话|手机|手机号|手机号码|联络电话|联系方式' },
  { id: 'whatsapp', label: 'WhatsApp', words: 'whatsapp|whatsapp number|whatsapp no|whatsapp link|wa|no whatsapp|wasap|whatsapp号码' },
  { id: 'email', label: 'Email', words: 'email|e-mail|email address|mail|emel|e-mel|alamat emel|邮箱|电邮|电子邮件|邮件|电子邮箱' },
  { id: 'facebook', label: 'Facebook', words: 'facebook|fb|facebook page|facebook url|脸书|面子书' },
  { id: 'instagram', label: 'Instagram', words: 'instagram|ig|instagram url|insta' },
  { id: 'social', label: 'Other social link', words: 'tiktok|social|social media|linkedin|youtube|xiaohongshu|media sosial|社交媒体|小红书|抖音' },
  { id: 'address', label: 'Address', words: 'address|full address|street|street address|location|address 1|alamat|alamat penuh|lokasi|jalan|地址|详细地址|公司地址' },
  { id: 'postcode', label: 'Postcode', words: 'postcode|post code|postal code|zip|zip code|poskod|邮编|邮政编码|邮区编号' },
  { id: 'city', label: 'City or town', words: 'city|town|area|bandar|bandaraya|pekan|kawasan|城市|市|市镇|地区' },
  { id: 'state', label: 'State', words: 'state|region|province|negeri|州|州属|省' },
  { id: 'lat', label: 'Latitude', words: 'lat|latitude|latitud|纬度' },
  { id: 'lng', label: 'Longitude', words: 'lng|lon|long|longitude|longitud|经度' },
  { id: 'rating', label: 'Rating', words: 'rating|stars|google rating|penilaian|评分' },
  { id: 'review_count', label: 'Review count', words: 'reviews|review count|number of reviews|no of reviews|ulasan|评论数|评价数' },
  { id: 'opening_hours', label: 'Opening hours', words: 'opening hours|hours|business hours|waktu operasi|waktu perniagaan|营业时间' },
  { id: 'tags', label: 'Tags', words: 'tags|tag|labels|label|tanda|标签' },
  { id: 'notes', label: 'Notes', words: 'notes|note|remarks|remark|comment|comments|catatan|nota|ulasan dalaman|备注|说明|注释' }
] as const;
export type ImportField = (typeof IMPORT_FIELDS)[number]['id'];
/** Field to column index. */
export type Mapping = Partial<Record<ImportField, number>>;

const headerKey = (h: string) => h.normalize('NFKC').toLowerCase().replace(/[()*:.]/g, ' ').replace(/[_\s]+/g, ' ').trim();
const WORDS = new Map<string, ImportField>(IMPORT_FIELDS.flatMap((f) => f.words.split('|').map((w) => [headerKey(w), f.id] as const)));

const PERSON = /person|\bpic\b|contact name|owner|director|pemilik|pengarah|orang|联系人|负责人|老板/;
/** Exact wording first, then a field word inside a longer header such as "Phone (office)". Each field is used once. */
export function suggestMapping(headers: string[]): Mapping {
  const out: Mapping = {};
  const keys = headers.map(headerKey);
  const take = (f: ImportField | undefined, i: number) => {
    if (f && out[f] === undefined && !Object.values(out).includes(i)) out[f] = i;
  };
  keys.forEach((k, i) => take(WORDS.get(k), i));
  const loose = [...WORDS].filter(([w]) => w.length > 3 || /[^\x00-\x7f]{2}/.test(w)).sort((a, b) => b[0].length - a[0].length);
  // "Contact person" is neither a business name nor a phone number. People's names are not imported.
  keys.forEach((k, i) => !PERSON.test(k) && take(loose.find(([w]) => (/[^\x00-\x7f]/.test(w) ? k.includes(w) : ` ${k} `.includes(` ${w} `)))?.[1], i));
  return out;
}

/** Files often start with a title line. The header is the first of the top rows that names at least two known columns. */
export function findHeaderRow(rows: string[][]): number {
  const known = (r: string[]) => Object.keys(suggestMapping(r)).length;
  const top = rows.slice(0, 10);
  const i = top.findIndex((r) => known(r) >= 2);
  if (i >= 0) return i;
  const one = top.findIndex((r) => known(r) >= 1);
  return one >= 0 ? one : top.findIndex((r) => r.some(Boolean));
}

const STATE_ALIASES: Record<string, string> = {
  johore: 'MY-01', jhr: 'MY-01', 'johor darul takzim': 'MY-01', 柔佛: 'MY-01', 吉打: 'MY-02', 吉兰丹: 'MY-03', malacca: 'MY-04', 马六甲: 'MY-04', 'n sembilan': 'MY-05', 'n9': 'MY-05', 森美兰: 'MY-05',
  彭亨: 'MY-06', 'pulau pinang': 'MY-07', 'p pinang': 'MY-07', pinang: 'MY-07', 槟城: 'MY-07', 槟州: 'MY-07', 霹雳: 'MY-08', 玻璃市: 'MY-09', 雪兰莪: 'MY-10', 雪州: 'MY-10', 登嘉楼: 'MY-11', 沙巴: 'MY-12',
  沙捞越: 'MY-13', 砂拉越: 'MY-13', 砂劳越: 'MY-13', kl: 'MY-14', 'k lumpur': 'MY-14', 'k l': 'MY-14', 'wilayah persekutuan': 'MY-14', 'wp kuala lumpur': 'MY-14', 'w p kuala lumpur': 'MY-14', 'wilayah persekutuan kuala lumpur': 'MY-14', 'federal territory of kuala lumpur': 'MY-14',
  吉隆坡: 'MY-14', 'wp labuan': 'MY-15', 'wilayah persekutuan labuan': 'MY-15', 纳闽: 'MY-15', 'wp putrajaya': 'MY-16', 'wilayah persekutuan putrajaya': 'MY-16', 布城: 'MY-16'
};
const STATES = new Map([...Object.entries(STATE_NAMES).flatMap(([c, n]) => [[n.toLowerCase(), c], [c.toLowerCase(), c]] as [string, string][]), ...Object.entries(STATE_ALIASES)]);
export const parseState = (s: string) => STATES.get(s.toLowerCase().replace(/[.,]/g, ' ').replace(/\s+/g, ' ').trim().replace(/(..)州$/, '$1')) ?? null;

const INDUSTRY = new Map(INDUSTRIES.flatMap((x) => [x.id, x.label.en, x.label.ms, x.label.zh, ...x.words, ...x.categories, ...x.categories.map((c) => c.replace(/_/g, ' '))].map((w) => [w.toLowerCase(), x.id] as const)).reverse());
export const parseIndustry = (s: string) => INDUSTRY.get(s.toLowerCase().replace(/\s+/g, ' ').trim()) ?? null;

export interface ParsedRow {
  /** Line in the spreadsheet as the person sees it, header included. */
  row: number;
  input: {
    name: string; trading_name?: string; industry?: string; category?: string; state?: string; city?: string; postcode?: string; address?: string; lat?: number; lng?: number;
    website_url?: string; email?: string; phone?: string; whatsapp_url?: string; socials?: string[]; rating?: number; review_count?: number; opening_hours?: string; tags?: string[];
  };
  notes: string | null;
  /** The row cannot be imported. */
  error: string | null;
  /** Fields left out because their value could not be used. The value is never repaired by guessing. */
  warnings: { field: ImportField; value: string; message: string }[];
}

/** Placeholders people type for "nothing". */
const BLANK = /^(-+|n\/?a|nil|none|null|tiada|无|没有|#n\/a|\.)$/i;
const SCIENTIFIC = /^\d(\.\d+)?e\+?\d+$/i;

export function parseRow(cells: string[], m: Mapping, row: number): ParsedRow {
  const raw = (f: ImportField) => {
    // PostgreSQL stores neither NUL characters nor half of a surrogate pair.
    const v = m[f] === undefined ? '' : uncell((cells[m[f]!] ?? '').replace(/\u0000/g, '').toWellFormed().trim()).trim();
    return BLANK.test(v) ? '' : v;
  };
  const warnings: ParsedRow['warnings'] = [];
  const warn = (field: ImportField, value: string, message: string) => void warnings.push({ field, value: value.slice(0, 120).toWellFormed(), message });
  const cut = (f: ImportField, max: number) => {
    const v = raw(f).replace(/\s+/g, ' ');
    if (v.length > max) warn(f, v, `Shortened to ${max} characters.`);
    return v.slice(0, max).toWellFormed() || undefined;
  };
  const input: ParsedRow['input'] = { name: cut('name', 300) ?? '' };
  const error = !input.name || !normalizeName(input.name) ? 'No business name.' : null;
  input.trading_name = cut('trading_name', 300);
  input.city = cut('city', 120);
  input.address = cut('address', 500);
  input.opening_hours = cut('opening_hours', 300);

  const industry = raw('industry');
  if (industry) {
    input.industry = parseIndustry(industry) ?? undefined;
    input.category = industry.slice(0, 80).toWellFormed();
    if (!input.industry) warn('industry', industry, 'Not one of our industries. Kept as a category only.');
  }
  const state = raw('state');
  if (state && !(input.state = parseState(state) ?? undefined)) warn('state', state, 'Not a Malaysian state. Left empty.');
  const postcode = raw('postcode');
  if (/^\d{5}$/.test(postcode)) input.postcode = postcode;
  else if (postcode) warn('postcode', postcode, /^\d{4}$/.test(postcode) ? 'Only 4 digits. The spreadsheet may have removed a leading zero. Left empty.' : 'Not a 5-digit postcode. Left empty.');

  const phone = raw('phone');
  if (phone) {
    // Several numbers in one cell: keep the first valid one and say so.
    const parts = phone.split(/\s*(?:[/,;|\n]|\bor\b|\batau\b|或)\s*/i).filter(Boolean);
    const good = SCIENTIFIC.test(phone) ? undefined : parts.map((p) => parsePhone(p)).find(Boolean);
    if (good) input.phone = good.e164;
    if (SCIENTIFIC.test(phone)) warn('phone', phone, 'The spreadsheet saved this number in scientific notation, so digits are missing. Left empty.');
    else if (!good) warn('phone', phone, 'Not a valid phone number. Left empty.');
    else if (parts.length > 1) warn('phone', phone, `More than one number. Kept ${good.display}.`);
  }
  const email = raw('email');
  if (email) {
    const parts = email.split(/[\s,;/]+/).filter(Boolean);
    const good = parts.map(cleanEmail).find(Boolean);
    if (good) input.email = good;
    if (!good) warn('email', email, 'Not a valid email address. Left empty.');
    else if (parts.length > 1) warn('email', email, `More than one address. Kept ${good}.`);
  }
  const site = raw('website_url');
  if (site && !(input.website_url = cleanUrl(site) ?? undefined)) warn('website_url', site, 'Not a public web address. Left empty.');
  const wa = raw('whatsapp');
  if (wa) {
    const url = cleanUrl(wa);
    const number = SCIENTIFIC.test(wa) ? null : parsePhone(wa);
    if (url && /(^|\.)(wa\.me|whatsapp\.com|wasap\.my)$/.test(new URL(url).hostname)) input.whatsapp_url = url;
    // The column itself says that this number uses WhatsApp, so the link states nothing new.
    else if (number) input.whatsapp_url = `https://wa.me/${number.e164.slice(1)}`;
    else warn('whatsapp', wa, 'Not a WhatsApp link or phone number. Left empty.');
  }
  const socials: string[] = [];
  for (const [f, host] of [['facebook', 'facebook.com'], ['instagram', 'instagram.com'], ['social', '']] as const) {
    const v = raw(f);
    if (!v) continue;
    // A bare handle in a Facebook or Instagram column is an address on that site.
    const url = cleanUrl(host && /^@?[\w.]{2,60}$/.test(v) && !/\.(com|my|net)$/i.test(v) ? `https://www.${host}/${v.replace(/^@/, '')}` : v);
    if (url && socialNetwork(url)) socials.push(url);
    else warn(f, v, 'Not a link to a social profile. Left empty.');
  }
  if (socials.length) input.socials = socials;

  const number = (f: 'lat' | 'lng' | 'rating' | 'review_count', min: number, max: number, whole = false) => {
    const v = raw(f);
    if (!v) return undefined;
    const n = Number(v.replace(/,(?=\d{3}\b)/g, ''));
    if (Number.isFinite(n) && n >= min && n <= max && (!whole || Number.isInteger(n))) return n;
    warn(f, v, `Expected a number from ${min} to ${max}. Left empty.`);
    return undefined;
  };
  const [lat, lng] = [number('lat', -90, 90), number('lng', -180, 180)];
  if (lat !== undefined && lng !== undefined && (lat || lng)) Object.assign(input, { lat, lng });
  input.rating = number('rating', 0, 5);
  input.review_count = number('review_count', 0, 10_000_000, true);
  const tags = raw('tags');
  if (tags) input.tags = [...new Set(tags.split(/[,;|，；]/).map((t) => t.trim().slice(0, 40).toWellFormed()).filter(Boolean))].slice(0, 30);
  return { row, input: Object.fromEntries(Object.entries(input).filter(([, v]) => v !== undefined)) as ParsedRow['input'], notes: raw('notes').slice(0, 5000).toWellFormed() || null, error, warnings };
}

const grams = (s: string) => new Set(s.split(' ').flatMap((w) => Array.from({ length: w.length + 1 }, (_, i) => `  ${w} `.slice(i, i + 3))));
/** Same measure as PostgreSQL's pg_trgm, so a file is compared the way the database compares it. */
export function similarity(a: string, b: string) {
  if (a === b) return a ? 1 : 0;
  const [x, y] = [grams(a), grams(b)];
  let n = 0;
  for (const g of x) if (y.has(g)) n++;
  return n / (x.size + y.size - n || 1);
}
export function metresBetween(a: { lat?: number; lng?: number }, b: { lat?: number; lng?: number }) {
  if (a.lat === undefined || a.lng === undefined || b.lat === undefined || b.lng === undefined) return null;
  const r = Math.PI / 180;
  const h = Math.sin(((b.lat - a.lat) * r) / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(((b.lng - a.lng) * r) / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
}

export const TEMPLATE_HEADER = ['Business name', 'Industry', 'Website', 'Phone', 'WhatsApp', 'Email', 'Facebook', 'Instagram', 'Address', 'Postcode', 'City', 'State', 'Tags', 'Notes'];
