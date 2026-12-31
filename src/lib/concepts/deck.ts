import type { Finding, FindingId } from '../intel';
import { directionById, paletteOf } from './directions';
import { motifFor, OBJECTS } from './art/objects';
import { esc } from './render/base';
import type { ConceptContent, ConceptFacts, DirectionId, Lang } from './schema';
import { STRINGS } from './strings';

type Tri = Record<Lang, string>;
const t = (en: string, zh: string, ms: string): Tri => ({ en, zh, ms });
const W = {
  title: t('A website idea for', '为您构想的网站', 'Idea laman web untuk'),
  by: t('Prepared by', '提案方', 'Disediakan oleh'),
  saw: t('What we saw on your website', '我们在您的网站上看到的', 'Apa yang kami lihat di laman web anda'),
  tested: t('Tested on', '测试日期', 'Diuji pada'),
  sawNote: t('Measured once by an automatic test of the home page. Some details may have changed since then.', '以上由自动测试对首页检查一次所得，部分内容之后可能已有变动。', 'Diukur sekali oleh ujian automatik pada halaman utama. Sebahagian butiran mungkin telah berubah.'),
  none: t('No website came up when we searched', '搜索时没有找到您的网站', 'Tiada laman web ditemui semasa carian'),
  noneText: t('We searched by name and location and found no website of your own. If you have one, please tell us and we will look at it first.', '我们按名称和地点搜索，没有找到您自己的网站。如果您已有网站，请告诉我们，我们会先看看。', 'Kami mencari mengikut nama dan lokasi dan tidak menemui laman web anda sendiri. Jika ada, beritahu kami dan kami akan melihatnya dahulu.'),
  searched: t('Searched on', '搜索日期', 'Dicari pada'),
  compare: t('Today, and what it could be', '现在，与可以成为的样子', 'Hari ini, dan apa yang boleh dicapai'),
  today: t('Your website today', '您现在的网站', 'Laman web anda hari ini'),
  idea: t('The idea', '构想', 'Idea kami'),
  desktop: t('On a computer', '在电脑上', 'Di komputer'),
  phone: t('In a customer’s hand', '在客人手中', 'Di tangan pelanggan'),
  phoneText: t('On a small screen the page keeps one clear next step, large buttons and your address within reach.', '在小屏幕上，页面保留清楚的下一步、够大的按钮，地址随手可得。', 'Pada skrin kecil, halaman mengekalkan satu langkah seterusnya yang jelas, butang besar dan alamat yang mudah dicapai.'),
  scope: t('What we would build', '我们会做什么', 'Apa yang akan kami bina'),
  estimate: t('Price ranges from our catalogue. This is an estimate, not a quotation. The final price depends on what we agree to build.', '价格范围取自我们的服务目录，仅为估算，并非正式报价。最终价格取决于双方确认的内容。', 'Julat harga daripada katalog kami. Ini anggaran, bukan sebut harga. Harga akhir bergantung pada skop yang dipersetujui.'),
  optional: t('Only if it helps', '有需要才做', 'Hanya jika berguna'),
  weeks: t('weeks', '周', 'minggu'),
  to: t('to', '至', 'hingga'),
  next: t('What happens next', '接下来', 'Langkah seterusnya'),
  steps: {
    en: [['Tell us what is wrong', 'The services and the wording are our suggestions. Correct them, or cross them out.'], ['Send us what is real', 'Photos of your place, your opening hours, your services and the languages your customers use.'], ['Agree on the scope', 'We put the pages, the price and the dates in writing before any work begins.']],
    zh: [['告诉我们哪里不对', '服务和文案只是我们的建议，请直接修改或划掉。'], ['给我们真实的资料', '店里的照片、营业时间、服务内容，以及客人使用的语言。'], ['确认范围', '动工之前，页面、价格和日期都会写清楚。']],
    ms: [['Beritahu kami apa yang salah', 'Perkhidmatan dan teks ini hanya cadangan kami. Betulkan, atau potong.'], ['Hantar yang sebenar', 'Gambar premis, waktu operasi, perkhidmatan dan bahasa yang digunakan pelanggan anda.'], ['Setuju dengan skop', 'Halaman, harga dan tarikh ditulis dengan jelas sebelum kerja bermula.']]
  } satisfies Record<Lang, [string, string][]>,
  art: t('Every illustration was drawn for this proposal. Your own photos would replace or join them.', '所有插图均为本提案原创绘制，之后可换成或加入您自己的照片。', 'Semua ilustrasi dilukis khas untuk cadangan ini. Gambar anda sendiri boleh menggantikan atau melengkapinya.')
};

/** What each catalogue item covers, in words for the owner. Items that only make sense after a conversation are shown as optional. */
const ITEM: Record<string, { text: Tri; optional?: boolean }> = {
  landing: { text: t('One page with your services, photos, opening hours, map, WhatsApp button and enquiry form.', '一页式网站：服务、照片、营业时间、地图、WhatsApp 按钮和咨询表单。', 'Satu halaman dengan perkhidmatan, gambar, waktu operasi, peta, butang WhatsApp dan borang pertanyaan.') },
  corporate: { text: t('Home, services, about and contact pages, WhatsApp button, enquiry form, and training to edit the content yourself.', '首页、服务、关于和联系页面，WhatsApp 按钮、咨询表单，并教您自行更新内容。', 'Halaman utama, perkhidmatan, tentang dan hubungi, butang WhatsApp, borang pertanyaan, serta latihan mengemas kini kandungan.') },
  booking: { text: t('Service pages, a booking form with times, confirmation messages and a simple calendar for your team.', '服务页面、可选时间的预约表单、确认信息，以及给团队用的简单日历。', 'Halaman perkhidmatan, borang tempahan dengan masa, mesej pengesahan dan kalendar ringkas untuk pasukan anda.') },
  ecommerce: { text: t('Product catalogue, cart, local online payment, order notifications and a simple stock list.', '商品目录、购物车、本地在线付款、订单通知和简单库存表。', 'Katalog produk, troli, bayaran dalam talian tempatan, notifikasi pesanan dan senarai stok ringkas.') },
  uiux: { text: t('A redesign of the main pages, handed over as a design file or applied to the current site.', '重新设计主要页面，交付设计稿，或直接套用在现有网站。', 'Reka bentuk semula halaman utama, diserahkan sebagai fail reka bentuk atau digunakan pada laman sedia ada.') },
  crm: { optional: true, text: t('One place for customers, bookings and follow-ups, if these are kept by hand today.', '如果客户、预约和跟进现在靠手写，可集中在一处管理。', 'Satu tempat untuk pelanggan, tempahan dan susulan, jika kini dicatat dengan tangan.') },
  automation: { optional: true, text: t('Automatic replies and reminders, if the same messages are typed every day.', '如果每天重复输入相同信息，可改为自动回复与提醒。', 'Balasan dan peringatan automatik, jika mesej yang sama ditaip setiap hari.') },
  'app-commerce': { optional: true, text: t('An ordering or booking app, if regular customers are a large part of your business.', '如果熟客占比高，可做点单或预约 App。', 'Aplikasi pesanan atau tempahan, jika pelanggan tetap merupakan sebahagian besar perniagaan.') },
  ops: { optional: true, text: t('A dashboard for stock and jobs, if these are tracked by hand.', '如果库存和工单靠人手记录，可做管理后台。', 'Papan pemuka stok dan kerja, jika kini direkod dengan tangan.') },
  webapp: { optional: true, text: t('Custom software, if ready-made tools do not fit the way you work.', '如果现成工具不适合您的做法，可做定制软件。', 'Perisian tersuai, jika alat sedia ada tidak sesuai dengan cara anda bekerja.') }
};

const n1 = (v: unknown, div = 1) => (Number(v) / div).toFixed(1);
/**
 * The same measurements in Chinese and Malay. English uses the analyser's own sentence. Each line must hold for every way the
 * check can fail or warn, so none of them says more than was measured.
 */
const FOUND: Partial<Record<FindingId, (v: Finding['value']) => [zh: string, ms: string]>> = {
  mobile_overflow: () => ['在宽 390 px 的手机上，页面比屏幕宽。', 'Halaman lebih lebar daripada skrin telefon 390 px.'],
  viewport_meta: () => ['页面没有正确设置手机的显示宽度。', 'Halaman tidak menetapkan lebar paparan telefon dengan betul.'],
  tap_targets: (v) => [`手机上有 ${v} 个按钮或链接小于 24 × 24 px。`, `${v} butang atau pautan lebih kecil daripada 24 × 24 px di telefon.`],
  text_size: (v) => [`手机上有 ${v}% 的文字小于 12 px。`, `${v}% teks lebih kecil daripada 12 px di telefon.`],
  booking: () => ['首页没有看到在线预约。', 'Tiada tempahan dalam talian ditemui di halaman utama.'],
  online_store: () => ['首页没有看到在线下单。', 'Tiada pesanan dalam talian ditemui di halaman utama.'],
  cta_clear: (v) => (v ? ['有下一步的按钮，但不在第一屏。', 'Butang langkah seterusnya ada, tetapi bukan pada skrin pertama.'] : ['没有按钮或链接请访客联系、预约或下单。', 'Tiada butang atau pautan yang mengajak pelawat menghubungi, menempah atau memesan.']),
  contact_form: () => ['首页没有咨询表单。', 'Tiada borang pertanyaan di halaman utama.'],
  whatsapp_link: () => ['首页没有 WhatsApp 链接。', 'Tiada pautan WhatsApp di halaman utama.'],
  phone_visible: (v) => (v ? ['电话号码不能直接点按拨打。', 'Nombor telefon tidak boleh ditekan untuk membuat panggilan.'] : ['首页没有找到电话号码。', 'Tiada nombor telefon ditemui di halaman utama.']),
  email_visible: () => ['首页没有找到电子邮箱。', 'Tiada alamat e-mel ditemui di halaman utama.'],
  load_time: (v) => [`桌面测试一次，加载用了 ${n1(v, 1000)} 秒。`, `Pemuatan mengambil ${n1(v, 1000)} saat dalam satu ujian desktop.`],
  page_weight: (v) => [`打开页面需要传输 ${n1(v, 1e6)} MB。`, `Halaman memindahkan ${n1(v, 1e6)} MB apabila dibuka.`],
  layout_shift: () => ['页面加载时，内容会移动。', 'Kandungan bergerak semasa halaman dimuatkan.'],
  https: () => ['页面没有使用加密连接（HTTPS）。', 'Halaman tidak menggunakan sambungan yang disulitkan (HTTPS).'],
  legacy_tech: () => ['页面源代码中有较旧的网页技术。', 'Kod sumber halaman menunjukkan teknologi web yang lama.'],
  copyright_year: (v) => [`版权标示的年份是 ${v}。`, `Notis hak cipta menunjukkan tahun ${v}.`],
  broken_links: (v) => [`首页有 ${v} 个链接打不开。`, `${v} pautan dari halaman utama tidak berfungsi.`],
  navigation: () => ['菜单很少，或没有菜单。', 'Menu terlalu sedikit atau tiada.'],
  title: (v) => (v ? [`页面标题有 ${v} 个字符，太短或太长。`, `Tajuk halaman mempunyai ${v} aksara, terlalu pendek atau terlalu panjang.`] : ['页面没有标题。', 'Halaman tidak mempunyai tajuk.']),
  meta_description: (v) => (v ? [`搜索说明有 ${v} 个字符，太短或太长。`, `Penerangan carian mempunyai ${v} aksara, terlalu pendek atau terlalu panjang.`] : ['没有给搜索结果的说明文字。', 'Tiada penerangan untuk hasil carian.']),
  og_tags: () => ['在 WhatsApp 或 Facebook 分享链接时，预览信息不完整。', 'Pratonton tidak lengkap apabila pautan dikongsi di WhatsApp atau Facebook.'],
  structured_data: () => ['没有给搜索引擎的商家资料。', 'Tiada data perniagaan berstruktur untuk enjin carian.'],
  h1: (v) => (v ? [`页面有 ${v} 个主标题，建议只有一个。`, `Halaman mempunyai ${v} tajuk utama. Satu disyorkan.`] : ['页面没有主标题。', 'Halaman tidak mempunyai tajuk utama.']),
  lang: () => ['页面没有标明语言。', 'Halaman tidak menyatakan bahasanya.'],
  font_count: (v) => [`页面用了 ${v} 种字体。`, `Halaman menggunakan ${v} jenis fon.`],
  images_alt: (v) => [`${v} 张图片没有文字说明。`, `${v} imej tiada penerangan teks.`],
  contrast: (v) => [`${v} 处文字与背景的对比不足。`, `${v} elemen teks kurang kontras dengan latar belakang.`],
  a11y: (v) => [`自动测试发现 ${v} 项其他无障碍问题。`, `Ujian automatik menemui ${v} isu kebolehcapaian lain.`]
};
/** In the order a visitor would notice them. Technical checks that an owner cannot see are left to the full report. */
const ORDER = Object.keys(FOUND) as FindingId[];

/** The findings worth showing an owner: failures first, then warnings. Never passes, facts or checks that could not run. */
export function deckFindings(findings: Finding[], lang: Lang, max = 6): string[] {
  const wide = findings.some((f) => f.id === 'mobile_overflow' && f.status === 'fail');
  // A missing viewport tag is why the page is too wide. Saying both would count one problem twice.
  const bad = findings.filter((f) => (f.status === 'fail' || f.status === 'warn') && FOUND[f.id] && !(wide && f.id === 'viewport_meta'));
  const rank = (f: Finding) => (f.status === 'fail' ? 0 : 100) + ORDER.indexOf(f.id);
  return bad.sort((a, b) => rank(a) - rank(b)).slice(0, max).map((f) => (lang === 'en' ? f.detail : FOUND[f.id]!(f.value)[lang === 'zh' ? 0 : 1]));
}

export interface DeckItem { id: string; name: string; low: number; high: number; weeks: [number, number] }
export interface DeckInput {
  content: ConceptContent;
  direction: DirectionId;
  language: Lang;
  org: string;
  author: string | null;
  facts: ConceptFacts;
  date: Date;
  /** Pictures of the concept as data: addresses. */
  shots: { desktop: string; beside: string; full: string; phones: string[] };
  /** The website as it was when tested. Null when there is no finished test. */
  site: { url: string; tested: string; findings: Finding[]; desktop: string | null; mobile: string | null } | null;
  /** Set only when a search has confirmed that there is no website. */
  noWebsite: { searched: string | null } | null;
  items: DeckItem[];
  fontCss?: string;
}

/** Headline weight of each direction, so the presentation reads like the page it shows. */
const HEAD: Record<DirectionId, string> = {
  folio: '', nocturne: 'h1,h2,h3{letter-spacing:.01em}', clear: 'h1,h2,h3{font-weight:700;letter-spacing:-.025em}', kakilima: ':lang(zh) h1,:lang(zh) h2,:lang(zh) h3{font-weight:900}',
  billboard: 'h1,h2,h3{font-weight:900;text-transform:uppercase;letter-spacing:-.01em;line-height:.95}', workshop: 'h1,h2,h3{font-weight:600}'
};

const LOCALE: Record<Lang, string> = { en: 'en-GB', zh: 'zh-CN', ms: 'ms-MY' };

/** A 16:9 presentation, one <section> per page, in the colours and type of the concept it presents. */
export function renderDeck(i: DeckInput): string {
  const l = i.language;
  const s = STRINGS[l];
  const dir = directionById[i.direction];
  const p = paletteOf(i.direction, i.content.palette);
  const day = (d: string | Date) => new Date(d).toLocaleDateString(LOCALE[l], { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' });
  const rm = (n: number) => `RM${Math.round(n).toLocaleString('en-MY')}`;
  const label = s.label(i.org, i.facts.name).replace(/\.\.$/, '.') + (i.facts.isSample ? ` ${s.sample}` : '');
  const page = (cls: string, body: string) => `<section class="${cls}">${body}<footer>${esc(label)}</footer></section>`;
  const h = (x: Tri) => `<h2>${esc(x[l])}</h2>`;
  const img = (src: string, alt: string, cls = '') => `<img class="${cls}" src="${src}" alt="${esc(alt)}">`;
  const [main, prop] = motifFor(i.content.art);
  const art = (id: string) => `<svg class="art" viewBox="0 0 400 400" aria-hidden="true">${OBJECTS[id]}</svg>`;
  const place = [i.facts.city, i.facts.state].filter((x, k, a) => x && a.indexOf(x) === k).join(', ');

  const pages: string[] = [];
  pages.push(page('cover', `<div class="txt"><h1><span>${esc(W.title[l])}</span> ${esc(i.content.brand)}</h1><div class="meta">${place ? `<p>${esc(place)}</p>` : ''}<p>${esc(W.by[l])} ${esc(i.org)}</p><p>${esc(day(i.date))}</p></div></div>${img(i.shots.desktop, W.idea[l], 'hero')}`));

  const found = i.site ? deckFindings(i.site.findings, l) : [];
  if (i.site && found.length)
    pages.push(page('saw', `<div>${h(W.saw)}<p class="lead">${esc(i.site.url.replace(/^https?:\/\/(www\.)?|\/$/g, ''))}<br>${esc(W.tested[l])} ${esc(day(i.site.tested))}</p>${i.site.desktop ? img(i.site.desktop, W.today[l], 'shot') : ''}</div><div><ol>${found.map((f) => `<li>${esc(f)}</li>`).join('')}</ol><p class="small">${esc(W.sawNote[l])}</p></div>`));
  else if (i.noWebsite) pages.push(page('none', `${h(W.none)}<p class="lead">${esc(W.noneText[l])}</p>${i.noWebsite.searched ? `<p class="small">${esc(W.searched[l])} ${esc(day(i.noWebsite.searched))}</p>` : ''}`));

  if (i.site?.desktop) {
    const side = (cap: Tri, note: string, desk: string, phone: string | null) => `<figure><figcaption><b>${esc(cap[l])}</b><span>${esc(note)}</span></figcaption><div class="pair">${img(desk, cap[l], 'shot')}${phone ? img(phone, cap[l], 'mini') : ''}</div></figure>`;
    pages.push(page('compare', `${h(W.compare)}<div class="two">${side(W.today, day(i.site.tested), i.site.desktop, i.site.mobile)}${side(W.idea, dir.label, i.shots.beside, i.site.mobile ? i.shots.phones[0]! : null)}</div>`));
  }
  pages.push(page('desk', `${img(i.shots.desktop, W.desktop[l], 'bleed')}<p class="cap">${esc(W.desktop[l])}</p>`));
  pages.push(page('phone', `<div class="txt">${h(W.phone)}<p class="lead">${esc(W.phoneText[l])}</p><p class="small">${esc(W.art[l])}</p></div><div class="phones">${i.shots.phones.map((x) => img(x, W.phone[l])).join('')}</div><div class="strip">${img(i.shots.full, W.desktop[l])}</div>`));

  if (i.items.length) {
    const row = (x: DeckItem) => { const it = ITEM[x.id]; return `<li><div><h3>${esc(x.name)}${it?.optional ? ` <em>${esc(W.optional[l])}</em>` : ''}</h3>${it ? `<p>${esc(it.text[l])}</p>` : ''}</div><p class="wk">${x.weeks[0]} ${esc(W.to[l])} ${x.weeks[1]} ${esc(W.weeks[l])}</p><p class="rm">${rm(x.low)} ${esc(W.to[l])} ${rm(x.high)}</p></li>`; };
    pages.push(page('scope', `${h(W.scope)}<ul>${i.items.map(row).join('')}</ul><p class="small">${esc(W.estimate[l])}</p>${i.items.length < 3 ? art(prop) : ''}`));
  }
  pages.push(page('next', `${h(W.next)}<ol>${W.steps[l].map(([a, b]) => `<li><h3>${esc(a)}</h3><p>${esc(b)}</p></li>`).join('')}</ol><p class="sign">${i.author ? `<b>${esc(i.author)}</b><br>` : ''}${esc(i.org)}</p>${art(main)}`));

  const css = `${i.fontCss ?? ''}:root{--disp:${dir.display};--body:${dir.body}}*{box-sizing:border-box;margin:0;padding:0}@page{size:1280px 720px;margin:0}
html{-webkit-print-color-adjust:exact;print-color-adjust:exact}body{font:400 19px/1.5 var(--body);color:${p.ink};width:1280px}
section{position:relative;width:1280px;height:720px;overflow:hidden;padding:64px 72px 60px;background:${p.bg};break-after:page}section:last-child{break-after:auto}
footer{position:absolute;z-index:5;left:0;right:0;bottom:0;padding:9px 72px;background:#101010;color:#fff;font-size:12.5px;line-height:1.3;overflow-wrap:anywhere}
h1,h2,h3{font-family:var(--disp);font-weight:400;text-wrap:balance;line-height:1.1}h2{font-size:46px;max-width:20ch;margin-bottom:22px}h3{font-size:25px;line-height:1.2}ol,ul{list-style:none}
.lead{color:${p.muted};font-size:19px;max-width:40ch}.small{color:${p.muted};font-size:15px;line-height:1.5;max-width:64ch}.shot{display:block;width:100%;aspect-ratio:16/10;object-fit:cover;object-position:top;outline:1px solid ${p.ink}26}
.cover{background:${p.field};color:${p.onField};display:grid;grid-template-columns:470px 1fr;gap:56px;padding-right:0}.cover .txt{display:flex;flex-direction:column;justify-content:space-between;padding-bottom:30px}.cover h1{font-size:${i.content.brand.length > 22 ? 50 : 62}px;overflow-wrap:break-word}.cover h1 span{display:block;font-size:.5em;line-height:1.25;margin-bottom:.45em}.cover .meta{font-size:18px;line-height:1.55}
.cover .hero{width:900px;height:600px;object-fit:cover;object-position:left top;margin-top:44px;box-shadow:0 0 0 1px ${p.onField}22}
.saw{display:grid;grid-template-columns:430px 1fr;gap:80px}.saw h2{font-size:40px}.saw .shot{margin-top:30px}.saw ol{border-top:2px solid ${p.ink}}.saw li{padding:17px 0;border-bottom:1px solid ${p.ink}33;font-size:20px;line-height:1.4;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}.saw .small{margin-top:20px}
.none{background:${p.field};color:${p.onField};display:flex;flex-direction:column;justify-content:center}.none h2{font-size:64px}.none .lead,.none .small{color:inherit;font-size:22px;margin-top:8px}
.compare h2{font-size:40px;margin-bottom:26px;max-width:none}.two{display:grid;grid-template-columns:1fr 1fr;gap:48px}figcaption{display:flex;justify-content:space-between;align-items:baseline;margin-bottom:12px;font-size:17px}figcaption span{color:${p.muted}}.pair{position:relative;padding-bottom:64px}.pair .mini{position:absolute;right:20px;bottom:0;width:128px;height:262px;object-fit:cover;object-position:top;border:5px solid #101010;border-radius:16px;background:#fff}
.desk{padding:0}.bleed{display:block;width:1280px;height:687px;object-fit:cover;object-position:top}.desk .cap{position:absolute;right:0;bottom:33px;background:${p.bg};color:${p.ink};padding:9px 18px;font-size:15px}
.phone{background:${p.field};color:${p.onField};display:grid;grid-template-columns:330px 1fr 190px;gap:44px;padding-right:0;padding-bottom:0}.phone .lead,.phone .small{color:inherit}.phone .small{margin-top:22px}.phones{display:flex;gap:20px;align-items:flex-start}.phones img{width:204px;height:442px;object-fit:cover;object-position:top;border:6px solid #101010;border-radius:22px;background:#fff}.phones img:nth-child(2){margin-top:56px}.phones img:nth-child(3){margin-top:20px}.strip{margin-top:-64px;height:720px;overflow:hidden}.strip img{display:block;width:190px}
.scope ul{border-top:2px solid ${p.ink};margin-bottom:24px}.scope li{display:grid;grid-template-columns:1fr 170px 270px;gap:32px;align-items:baseline;padding:26px 0;border-bottom:1px solid ${p.ink}33}.scope h3{font-size:30px}.scope li p{color:${p.muted};font-size:18px;max-width:52ch;margin-top:4px}.scope .rm{color:${p.ink}!important;font-size:20px!important;font-weight:600;text-align:right;white-space:nowrap}.scope em{font:400 15px var(--body);color:${p.muted};margin-left:8px;text-transform:none;letter-spacing:0}
.next{background:${p.field};color:${p.onField}}.next ol{width:700px;margin-top:34px;border-top:2px solid ${p.onField}}.next li{display:grid;grid-template-columns:250px 1fr;gap:32px;padding:20px 0;border-bottom:1px solid ${p.onField}44}.next li p{font-size:18px}.sign{position:absolute;left:72px;bottom:70px;font-size:19px}.art{position:absolute;right:64px;bottom:33px;width:400px;height:400px}.scope .art{width:${i.items.length > 1 ? 210 : 360}px;height:${i.items.length > 1 ? 210 : 360}px}.scope .wk{white-space:nowrap}
.a{fill:${p.a}}.b{fill:${p.b}}.c{fill:${p.c}}.p{fill:${p.p}}.d{fill:${p.d}}.s{fill:${p.d};opacity:.2}.h{fill:#fff;opacity:.3}.l,.w,.la,.lb,.lc{fill:none;stroke-linecap:round;stroke-linejoin:round}.l{stroke:${p.d}}.w{stroke:${p.p}}.la{stroke:${p.a}}.lb{stroke:${p.b}}.lc{stroke:${p.c}}
${HEAD[i.direction]}
:lang(zh) h1,:lang(zh) h2,:lang(zh) h3{line-height:1.25;word-break:keep-all;overflow-wrap:anywhere}`;
  return `<!doctype html><html lang="${s.locale}"><head><meta charset="utf-8"><title>${esc(W.title[l])} ${esc(i.content.brand)}</title><style>${css}</style></head><body>${pages.join('')}</body></html>`;
}
