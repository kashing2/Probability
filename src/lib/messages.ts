import type { EvidenceItem, FindingId } from './intel';

/**
 * Draft outreach. Every draft opens with one observed fact, says who is writing, asks one question and offers a way out.
 * Drafts never mention scores, never claim lost sales and never suggest an earlier conversation.
 */
export const CHANNELS = [
  { id: 'whatsapp', label: 'WhatsApp' }, { id: 'email', label: 'Email' }, { id: 'instagram', label: 'Instagram' }, { id: 'facebook', label: 'Facebook' },
  { id: 'phone', label: 'Phone call notes' }, { id: 'visit', label: 'Visit notes' }
] as const;
export const LANGUAGES = [{ id: 'en', label: 'English' }, { id: 'ms', label: 'Bahasa Melayu' }, { id: 'zh', label: '简体中文' }, { id: 'manglish', label: 'Malaysian English' }] as const;
export const TONES = [
  { id: 'professional', label: 'Professional' }, { id: 'friendly', label: 'Friendly' }, { id: 'casual', label: 'Casual' }, { id: 'premium', label: 'Premium' }, { id: 'direct', label: 'Direct' }, { id: 'consultative', label: 'Consultative' }
] as const;
export type Channel = (typeof CHANNELS)[number]['id'];
export type Language = (typeof LANGUAGES)[number]['id'];
export type Tone = (typeof TONES)[number]['id'];
/** Notes for a person to speak from. Nothing is written to the business. */
export const isSpoken = (c: Channel) => c === 'phone' || c === 'visit';

type Hook = 'no_website' | 'not_listed' | 'down' | 'mobile' | 'small' | 'booking' | 'store' | 'cta' | 'form' | 'speed' | 'whatsapp' | 'https' | 'year' | 'links' | 'preview' | 'none';
type Offer = 'site' | 'booking' | 'store' | 'refresh' | 'general';
const FROM_FINDING: [FindingId, Hook][] = [
  ['mobile_overflow', 'mobile'], ['viewport_meta', 'mobile'], ['booking', 'booking'], ['online_store', 'store'], ['cta_clear', 'cta'], ['contact_form', 'form'], ['https', 'https'], ['load_time', 'speed'],
  ['text_size', 'small'], ['tap_targets', 'small'], ['copyright_year', 'year'], ['whatsapp_link', 'whatsapp'], ['broken_links', 'links'], ['og_tags', 'preview']
];
const OFFER: Record<Hook, Offer> = { no_website: 'site', not_listed: 'site', down: 'site', mobile: 'refresh', small: 'refresh', booking: 'booking', store: 'store', cta: 'refresh', form: 'refresh', speed: 'refresh', whatsapp: 'refresh', https: 'refresh', year: 'refresh', links: 'refresh', preview: 'refresh', none: 'general' };

export interface HookFact { hook: Hook; evidence: string[]; value?: string }
/** The observed facts a message may open with, most useful first. */
export function hooks(evidence: EvidenceItem[]): HookFact[] {
  const out: HookFact[] = [];
  const has = (id: string) => evidence.some((e) => e.id === id);
  if (has('no_website')) out.push({ hook: 'no_website', evidence: ['no_website'] });
  else if (has('website_down')) out.push({ hook: 'down', evidence: ['website_down'] });
  else if (has('no_website_listed')) out.push({ hook: 'not_listed', evidence: ['no_website_listed'] });
  for (const [id, hook] of FROM_FINDING) {
    const e = evidence.find((x) => x.finding === id && !x.ok);
    if (e && !out.some((o) => o.hook === hook)) out.push({ hook, evidence: [e.id], value: hook === 'year' ? /\b(?:19|20)\d\d\b/.exec(e.statement)?.[0] : undefined });
  }
  return out;
}

interface Pack {
  greet: Record<Tone, string>;
  found: { listing: string; other: string };
  hook: Record<Hook, string>;
  offer: Record<Offer, string>;
  ask: Record<Tone, string>;
  concept: string;
  project: string;
  optOut: string;
  regards: Record<Tone, string>;
  subject: { site: string; have: string };
  also: string;
  notes: { opening: string; saw: string; questions: string; replies: string; close: string; before: string; after: string; bring: string; nothing: string };
  prep: string[];
  bring: string[];
  ask4: Record<Offer, string[]>;
  objections: [string, string][];
  permission: string;
  closing: string;
  afterwards: string[];
}

const en: Pack = {
  greet: { professional: 'Hello, I am {s} from {o}.', friendly: 'Hi, {s} here from {o}.', casual: 'Hi! {s} from {o}.', premium: 'Good day. My name is {s}, writing on behalf of {o}.', direct: 'Hi, {s} from {o}.', consultative: 'Hello, this is {s} from {o}.' },
  found: { listing: 'I found {n} in a public business listing.', other: 'I have been looking at {n}.' },
  hook: {
    no_website: 'I searched for your website and could not find one.', not_listed: 'The listing does not show a website.', down: 'When I tried your website, it did not open.', mobile: 'When I opened your website on a phone screen, the page did not fit.',
    small: 'On a phone screen, some of the text or buttons on your website are quite small.', booking: 'I did not see a way to book online on your home page.', store: 'I did not see a way to order online on your home page.', cta: 'On your home page it was not clear what a new customer should do next.',
    form: 'I did not see an enquiry form on your home page.', speed: 'Your home page took a few seconds to appear when I opened it.', whatsapp: 'I did not see a WhatsApp link on your home page.', https: 'Your website opens without a secure connection, so browsers mark it as not secure.',
    year: 'The copyright year on your website still says {v}.', links: 'Some links on your home page did not open for me.', preview: 'When your website link is shared in a chat, it comes up without a proper preview.', none: ''
  },
  offer: {
    site: 'We build simple websites where customers can check your services, hours and location, then message you directly.', booking: 'We build booking pages that let customers pick a time and send you the details, even after hours.', store: 'We build online stores where customers can browse and order without a long chat.',
    refresh: 'We help businesses tidy up exactly this kind of thing, usually without starting from zero.', general: 'We design websites and simple systems for local businesses.'
  },
  ask: { professional: 'Would you be open to a short call this week?', friendly: 'Would you like to see a quick idea of how it could look?', casual: 'Want me to show you a quick idea?', premium: 'If this is of interest, I would be glad to prepare a private design proposal for you.', direct: 'Shall I send you a design idea? No obligation.', consultative: 'May I ask how new customers usually find and contact you today?' },
  concept: 'I put together an unofficial design idea for {n}. It is private, and only this link opens it: {u}', project: 'One of our projects, to give you an idea of our work: {u}',
  optOut: 'If you would rather not hear from us, just tell me and I will not write again.',
  regards: { professional: 'Kind regards,', friendly: 'Thanks,', casual: 'Cheers,', premium: 'With kind regards,', direct: 'Thanks,', consultative: 'Kind regards,' },
  subject: { site: 'A website for {n}', have: 'A note about the {n} website' }, also: 'I also noticed:',
  notes: { before: 'Before you call', bring: 'Bring', opening: 'Opening', saw: 'What we saw', questions: 'Ask', replies: 'If they say', close: 'Close', after: 'Afterwards', nothing: 'No website findings yet. Analyse the website first, or keep the call to questions.' },
  prep: ['Check the opening hours and avoid their busy time.', 'Open their public page so you can refer to it.', 'Have your calendar ready.'],
  bring: ['A phone or tablet with one relevant project open.', 'Your business card.', 'This page. Do not hand it over: it contains internal notes.'],
  permission: 'Is this a good time for two minutes?',
  ask4: {
    site: ['When someone hears about you, where do they go to check your services or prices?', 'Did you have a website before?', 'Who would look after it?'], booking: ['How do customers book with you now?', 'Who answers when you are closed or busy?', 'What details do you need before you confirm a time?'],
    store: ['Do you take orders on WhatsApp or a marketplace now?', 'Which items do people ask for most?', 'How do you handle delivery?'], refresh: ['Who looks after your website now?', 'What would you change first?', 'What do you want visitors to do on it?'], general: ['Where do most new customers come from?', 'What takes up the most admin time?', 'What would you like to be easier?']
  },
  objections: [['We are not interested.', 'No problem, thank you for telling me. I will not call again.'], ['Facebook is enough for us.', 'That is fair, and it clearly works for you. May I ask whether people ever ask for prices or hours that are already posted?'], ['How much is it?', 'It depends on what you need. I would rather ask three questions first than guess. Is that all right?']],
  closing: 'May I send one design idea, and check with you again on a day you choose?', afterwards: ['Log the call and the answer in KODE SCOUT.', 'If they said no, set the lead to Do Not Contact.']
};
const ms: Pack = {
  greet: { professional: 'Assalamualaikum dan salam sejahtera. Saya {s} dari {o}.', friendly: 'Salam, saya {s} dari {o}.', casual: 'Hai, {s} dari {o} di sini.', premium: 'Salam sejahtera. Nama saya {s}, mewakili {o}.', direct: 'Salam, {s} dari {o}.', consultative: 'Salam sejahtera, saya {s} dari {o}.' },
  found: { listing: 'Saya jumpa {n} dalam senarai perniagaan awam.', other: 'Saya ada melihat maklumat tentang {n}.' },
  hook: {
    no_website: 'Saya cuba cari laman web anda tetapi tidak menjumpainya.', not_listed: 'Senarai itu tidak menunjukkan laman web.', down: 'Laman web anda tidak dapat dibuka semasa saya mencubanya.', mobile: 'Apabila saya buka laman web anda pada skrin telefon, halamannya tidak muat.',
    small: 'Pada skrin telefon, sebahagian teks atau butang di laman web anda agak kecil.', booking: 'Saya tidak nampak cara untuk membuat tempahan dalam talian di halaman utama anda.', store: 'Saya tidak nampak cara untuk membuat pesanan dalam talian di halaman utama anda.', cta: 'Di halaman utama anda, langkah seterusnya untuk pelanggan baharu kurang jelas.',
    form: 'Saya tidak nampak borang pertanyaan di halaman utama anda.', speed: 'Halaman utama anda mengambil beberapa saat untuk muncul semasa saya membukanya.', whatsapp: 'Saya tidak nampak pautan WhatsApp di halaman utama anda.', https: 'Laman web anda dibuka tanpa sambungan selamat, jadi pelayar menandakannya sebagai tidak selamat.',
    year: 'Tahun hak cipta di laman web anda masih {v}.', links: 'Beberapa pautan di halaman utama anda tidak dapat dibuka.', preview: 'Apabila pautan laman web anda dikongsi dalam chat, pratontonnya tidak lengkap.', none: ''
  },
  offer: {
    site: 'Kami membina laman web ringkas supaya pelanggan boleh semak servis, waktu operasi dan lokasi, kemudian terus mesej anda.', booking: 'Kami membina halaman tempahan supaya pelanggan boleh pilih masa dan hantar butiran, walaupun selepas waktu operasi.', store: 'Kami membina kedai dalam talian supaya pelanggan boleh lihat dan pesan dengan mudah.',
    refresh: 'Kami membantu perniagaan membaiki perkara seperti ini, biasanya tanpa perlu bermula dari kosong.', general: 'Kami mereka bentuk laman web dan sistem ringkas untuk perniagaan tempatan.'
  },
  ask: { professional: 'Bolehkah kita berbual sebentar melalui telefon minggu ini?', friendly: 'Nak tengok idea ringkas bagaimana rupanya nanti?', casual: 'Nak saya tunjukkan satu idea ringkas?', premium: 'Jika berminat, saya berbesar hati menyediakan cadangan reka bentuk secara peribadi untuk anda.', direct: 'Boleh saya hantar satu idea reka bentuk? Tiada sebarang komitmen.', consultative: 'Boleh saya tahu, bagaimana pelanggan baharu biasanya mencari dan menghubungi anda sekarang?' },
  concept: 'Saya ada sediakan satu idea reka bentuk tidak rasmi untuk {n}. Ia peribadi dan hanya boleh dibuka melalui pautan ini: {u}', project: 'Ini salah satu projek kami sebagai gambaran: {u}',
  optOut: 'Jika anda tidak mahu menerima mesej daripada kami, beritahu sahaja dan saya tidak akan menghubungi lagi.',
  regards: { professional: 'Yang benar,', friendly: 'Terima kasih,', casual: 'Terima kasih,', premium: 'Salam hormat,', direct: 'Terima kasih,', consultative: 'Salam hormat,' },
  subject: { site: 'Laman web untuk {n}', have: 'Tentang laman web {n}' }, also: 'Saya juga perasan:',
  notes: { before: 'Sebelum menelefon', bring: 'Bawa', opening: 'Pembukaan', saw: 'Apa yang kami lihat', questions: 'Tanya', replies: 'Jika mereka kata', close: 'Penutup', after: 'Selepas itu', nothing: 'Belum ada dapatan laman web. Analisis laman web dahulu, atau fokus kepada soalan sahaja.' },
  prep: ['Semak waktu operasi dan elakkan waktu sibuk mereka.', 'Buka halaman awam mereka supaya mudah dirujuk.', 'Sediakan kalendar anda.'],
  bring: ['Telefon atau tablet dengan satu projek yang berkaitan.', 'Kad perniagaan.', 'Halaman ini. Jangan serahkan kerana ia mengandungi nota dalaman.'],
  permission: 'Boleh saya ambil masa dua minit?',
  ask4: {
    site: ['Apabila orang dengar tentang anda, di mana mereka semak servis atau harga?', 'Pernahkah anda ada laman web sebelum ini?', 'Siapa yang akan menguruskannya?'], booking: ['Bagaimana pelanggan membuat tempahan sekarang?', 'Siapa yang menjawab ketika tutup atau sibuk?', 'Apakah butiran yang anda perlukan sebelum mengesahkan masa?'],
    store: ['Adakah anda terima pesanan melalui WhatsApp atau marketplace sekarang?', 'Barang apa yang paling kerap ditanya?', 'Bagaimana anda uruskan penghantaran?'], refresh: ['Siapa yang menguruskan laman web sekarang?', 'Apa yang anda mahu ubah dahulu?', 'Apa yang anda mahu pelawat lakukan?'], general: ['Dari mana kebanyakan pelanggan baharu datang?', 'Kerja pentadbiran apa yang paling memakan masa?', 'Apa yang anda mahu jadi lebih mudah?']
  },
  objections: [['Kami tidak berminat.', 'Tidak mengapa, terima kasih kerana beritahu. Saya tidak akan menghubungi lagi.'], ['Facebook sudah cukup.', 'Faham, dan nampaknya ia berkesan untuk anda. Boleh saya tahu, masih adakah orang bertanya harga atau waktu operasi yang sudah dipaparkan?'], ['Berapa harganya?', 'Bergantung pada keperluan. Boleh saya tanya tiga soalan dahulu daripada meneka?']],
  closing: 'Boleh saya hantar satu idea reka bentuk, dan hubungi semula pada hari yang anda pilih?', afterwards: ['Rekod panggilan dan jawapannya dalam KODE SCOUT.', 'Jika mereka menolak, tukar status kepada Do Not Contact.']
};
const zh: Pack = {
  greet: { professional: '您好，我是{o}的{s}。', friendly: '您好，我是{s}，来自{o}。', casual: '嗨，我是{o}的{s}。', premium: '您好，我是{s}，谨代表{o}与您联系。', direct: '您好，{o}的{s}。', consultative: '您好，我是{o}的{s}。' },
  found: { listing: '我在公开的商家资料里看到{n}。', other: '我最近留意到{n}。' },
  hook: {
    no_website: '我搜索了您的网站，但没有找到。', not_listed: '资料上没有显示网站。', down: '我尝试打开您的网站时，页面打不开。', mobile: '我用手机屏幕打开您的网站时，页面显示不完整，需要左右滑动或放大。', small: '在手机屏幕上，您网站的部分文字或按钮偏小。', booking: '我在首页上没有看到网上预约的方式。',
    store: '我在首页上没有看到网上下单的方式。', cta: '在首页上，新顾客不太容易看出下一步该怎么做。', form: '我在首页上没有看到咨询表格。', speed: '我打开您的首页时，等了几秒内容才出现。', whatsapp: '我在首页上没有看到 WhatsApp 链接。', https: '您的网站没有使用安全连接，浏览器会显示“不安全”。',
    year: '您网站上的版权年份还是 {v}。', links: '首页上有些链接我打不开。', preview: '在聊天里分享您的网站链接时，没有完整的预览图和说明。', none: ''
  },
  offer: {
    site: '我们为商家制作简洁的网站，让顾客查看服务、营业时间和地点，并直接发信息给您。', booking: '我们制作预约页面，让顾客自己选时间并留下资料，打烊后也可以。', store: '我们制作网上商店，让顾客轻松浏览和下单。', refresh: '我们协助商家改善这类问题，通常不需要从零开始。', general: '我们为本地商家设计网站和简单的管理系统。'
  },
  ask: { professional: '请问这周方便简短通个电话吗？', friendly: '想看看大概可以做成什么样子吗？', casual: '要不要我发个小构想给您看看？', premium: '如果您有兴趣，我很乐意为您准备一份私人设计提案。', direct: '我可以发一个设计构想给您吗？没有任何约束。', consultative: '想请教一下，新顾客现在通常是怎么找到并联系您的？' },
  concept: '我为{n}准备了一份非官方的设计构想，仅供您私下参考，只有这个链接可以打开：{u}', project: '这是我们做过的其中一个项目，供您参考：{u}', optOut: '如果您不希望收到我们的信息，告诉我一声，我不会再打扰。',
  regards: { professional: '此致', friendly: '谢谢', casual: '谢谢', premium: '敬祝商祺', direct: '谢谢', consultative: '此致' },
  subject: { site: '关于{n}的网站', have: '关于{n}网站的一点观察' }, also: '另外我还注意到：',
  notes: { before: '致电之前', bring: '携带', opening: '开场', saw: '我们看到的情况', questions: '可以问', replies: '如果对方说', close: '结束时', after: '之后', nothing: '目前还没有网站分析结果。请先分析网站，或只以提问为主。' },
  prep: ['先查看营业时间，避开繁忙时段。', '打开对方的公开页面，方便参考。', '准备好您的日历。'], bring: ['手机或平板，先打开一个相关项目。', '名片。', '这份笔记。请勿交给对方，里面有内部资料。'], permission: '请问现在方便聊两分钟吗？',
  ask4: {
    site: ['别人听说您之后，会去哪里查看服务或价格？', '之前有做过网站吗？', '平时会由谁来管理？'], booking: ['顾客现在怎么预约？', '打烊或忙的时候由谁回复？', '确认时间之前，您需要哪些资料？'], store: ['现在是通过 WhatsApp 还是电商平台接单？', '顾客最常问哪些产品？', '送货怎么安排？'],
    refresh: ['现在网站由谁管理？', '您最想先改哪里？', '您希望访客在网站上做什么？'], general: ['新顾客大多从哪里来？', '哪些行政工作最花时间？', '您希望什么事情能更轻松？']
  },
  objections: [['我们没有兴趣。', '没关系，谢谢您告诉我，我不会再打扰。'], ['有 Facebook 就够了。', '明白，看来对您很有效。想请教一下，还会有人问已经公布的价格或营业时间吗？'], ['多少钱？', '要看您的需要。我想先问三个问题，而不是随便报价，可以吗？']],
  closing: '我可以发一个设计构想给您，再约您方便的日子联系吗？', afterwards: ['在 KODE SCOUT 记录通话和对方的回答。', '如果对方拒绝，请把状态改为 Do Not Contact。']
};
const manglish: Pack = {
  greet: { professional: 'Hi, {s} here from {o}.', friendly: 'Hi boss, {s} here from {o}.', casual: 'Hi boss! {s} from {o} here.', premium: 'Good day, {s} here from {o}.', direct: 'Hi, {s} from {o}.', consultative: 'Hi, {s} here from {o}. Hope business is good.' },
  found: { listing: 'I saw {n} on a public business listing.', other: 'I was having a look at {n}.' },
  hook: {
    no_website: 'Tried to find your website but cannot find leh.', not_listed: 'The listing got no website there.', down: 'Tried your website just now but it cannot open.', mobile: 'I opened your website on phone size, the page cannot fit the screen.', small: 'On phone, some of the words and buttons on your website quite small.', booking: 'Didn’t see any way to book online on your home page.',
    store: 'Didn’t see any way to order online on your home page.', cta: 'On your home page, new customer may not know what to click next.', form: 'Didn’t see any enquiry form on your home page.', speed: 'Your home page took a few seconds to come out when I opened it.', whatsapp: 'Didn’t see any WhatsApp link on your home page.', https: 'Your website got no secure connection, so the browser shows “not secure”.',
    year: 'The copyright year on your website still says {v}.', links: 'A few links on your home page cannot open.', preview: 'When people share your website link, the preview doesn’t come out properly.', none: ''
  },
  offer: { site: 'We do simple websites, so customers can check your services, opening hours and location, then just WhatsApp you.', booking: 'We do booking pages, so customers can pick a time themselves, even after you close shop.', store: 'We do online stores, so customers can see and order easily.', refresh: 'We help businesses settle this kind of thing, usually no need to redo everything.', general: 'We do websites and simple systems for local businesses.' },
  ask: { professional: 'Can we have a short call this week?', friendly: 'Want to see a quick idea of how it can look?', casual: 'I show you one quick idea, can?', premium: 'If you’re keen, I can prepare a private design proposal for you.', direct: 'Can I send you one design idea? No obligation.', consultative: 'Can I ask, how do new customers usually find you and contact you now?' },
  concept: 'I did an unofficial design idea for {n}. It’s private, only this link can open: {u}', project: 'This is one of our projects, so you can get an idea: {u}', optOut: 'If you don’t want messages from us, just let me know ya, I won’t message again.',
  regards: { professional: 'Thanks,', friendly: 'Thanks ya,', casual: 'Thanks boss,', premium: 'Thank you,', direct: 'Thanks,', consultative: 'Thank you,' },
  subject: { site: 'Website for {n}', have: 'About the {n} website' }, also: 'Also noticed:', notes: en.notes, prep: en.prep, bring: en.bring, permission: 'Can I take two minutes of your time?',
  ask4: {
    site: ['When people hear about you, where do they go to check your services or price?', 'Got website before?', 'Who will take care of it?'], booking: ['Now customers book how?', 'When you’re closed or busy, who replies?', 'What details do you need before you confirm?'],
    store: ['Now you take orders on WhatsApp or Shopee?', 'Which items do people ask for most?', 'Delivery how do you settle?'], refresh: ['Who is taking care of your website now?', 'If can change one thing first, what would it be?', 'You want people to do what on the website?'], general: ['New customers mostly come from where?', 'Which admin work takes the most time?', 'What do you want to make easier?']
  },
  objections: [['Not interested lah.', 'No problem, thanks for telling me. I won’t call again.'], ['Facebook enough already.', 'Fair, looks like it works for you. Do people still ask for price or opening hours even though it’s posted?'], ['How much?', 'Depends on what you need. Can I ask three questions first, better than I simply guess?']],
  closing: 'Can I send you one idea, then check back on a day you’re free?', afterwards: en.afterwards
};
export const PACKS: Record<Language, Pack> = { en, ms, zh, manglish };

export interface DraftInput {
  channel: Channel;
  language: Language;
  tone: Tone;
  business: { name: string };
  /** Whether the business came from a public listing, so the message can say so truthfully. */
  fromListing: boolean;
  sender: string;
  studio: string;
  signature?: string;
  evidence: EvidenceItem[];
  hasWebsite: boolean;
  /** Private link to an unofficial concept, pasted by the user. */
  conceptUrl?: string | null;
  /** A project the client has agreed may be shown. */
  projectUrl?: string | null;
}
export interface Draft { subject: string | null; body: string; evidence: string[] }

/** Company names without legal suffixes or bracketed notes read naturally in a message. */
export const spokenName = (n: string) => n.replace(/\s*[(（][^)）]*[)）]\s*/g, ' ').replace(/\s+(sdn\.?\s*bhd\.?|bhd\.?|plt|enterprise|\(m\))\b\.?/gi, '').replace(/\s+/g, ' ').trim() || n;

/** Chinese text set with Latin words reads better with a thin gap between them. */
const spaced = (t: string) => t.replace(/([\u4e00-\u9fff])([A-Za-z0-9])/g, '$1 $2').replace(/([A-Za-z0-9])([\u4e00-\u9fff])/g, '$1 $2');

export function composeDraft(i: DraftInput): Draft {
  const d = compose(i);
  return i.language === 'zh' ? { ...d, subject: d.subject && spaced(d.subject), body: spaced(d.body) } : d;
}

function compose(i: DraftInput): Draft {
  const p = PACKS[i.language];
  const facts = hooks(i.evidence);
  const first = facts[0];
  const hook: Hook = first?.hook ?? 'none';
  const offer = OFFER[hook];
  const vars: Record<string, string> = { n: spokenName(i.business.name), s: i.sender, o: i.studio, u: '' };
  // The name is inserted by function so that "$&" in a business name is not treated as a pattern.
  const f = (t: string, extra: Record<string, string> = {}) => t.replace(/\{(\w)\}/g, (_, k: string) => ({ ...vars, ...extra })[k] ?? '');
  const gap = i.language === 'zh' ? '' : ' ';
  const seen = (h: HookFact) => f(p.hook[h.hook], { v: h.value ?? '' });
  const found = f(i.fromListing ? p.found.listing : p.found.other);
  const intro = [f(p.greet[i.tone])];
  const observation = [found, first && (hook !== 'not_listed' || i.fromListing) ? seen(first) : ''].filter(Boolean).join(gap);

  if (isSpoken(i.channel)) {
    const n = p.notes;
    const section = (title: string, lines: string[]) => `${title}\n${lines.map((l) => `- ${l}`).join('\n')}`;
    return {
      subject: null, evidence: facts.slice(0, 4).flatMap((x) => x.evidence),
      body: [
        section(i.channel === 'phone' ? n.before : n.bring, i.channel === 'phone' ? p.prep : p.bring),
        section(n.opening, [[...intro, found].join(gap), p.permission]),
        section(n.saw, facts.length ? facts.slice(0, 4).map(seen) : [n.nothing]),
        section(n.questions, p.ask4[offer]),
        section(n.replies, p.objections.map(([q, a]) => (i.language === 'zh' ? `“${q}” ${a}` : `"${q}" ${a}`))),
        section(n.close, [p.closing]),
        section(n.after, p.afterwards)
      ].join('\n\n')
    };
  }
  const links = [i.conceptUrl && f(p.concept, { u: i.conceptUrl }), i.projectUrl && f(p.project, { u: i.projectUrl })].filter((x): x is string => !!x);
  if (i.channel === 'email') {
    const more = facts.slice(1, 3);
    return {
      subject: f(i.hasWebsite ? p.subject.have : p.subject.site), evidence: facts.slice(0, 3).flatMap((x) => x.evidence),
      body: [[...intro, observation].join(gap), more.length ? `${p.also}\n${more.map((m) => `- ${seen(m)}`).join('\n')}` : '', f(p.offer[offer]), ...links, p.ask[i.tone], p.optOut, [p.regards[i.tone], i.signature?.trim() || `${i.sender}\n${i.studio}`].join('\n')].filter(Boolean).join('\n\n')
    };
  }
  return { subject: null, evidence: first?.evidence ?? [], body: [[...intro, observation].join(gap), f(p.offer[offer]), ...links, p.ask[i.tone], p.optOut].join('\n\n') };
}

/** Phrases that offer a way out, used to refuse a model draft that forgot one. */
export const hasOptOut = (t: string) => /(rather not|don.t want|not wish|won.t (message|write|contact)|will not (write|message|contact)|tidak mahu|tidak akan menghubungi|不希望|不会再打扰|不再打扰)/i.test(t);
