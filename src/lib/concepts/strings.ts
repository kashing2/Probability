import type { Lang, Mode } from './schema';

/** Fixed interface words of a generated page. */
export interface Strings {
  locale: string;
  label: (org: string, name: string) => string;
  sample: string;
  skip: string; menu: string; close: string;
  nav: { services: string; about: string; steps: string; booking: string; contact: string };
  suggested: string; confirm: string; choose: string;
  address: string; phone: string; hours: string; email: string; location: string;
  hoursMissing: string; addressMissing: string; phoneMissing: string;
  maps: string; call: string; whatsapp: string;
  form: { service: string; date: string; time: string; name: string; phone: string; people: string; nights: string; details: string; item: string; area: string; times: string; want: string; on: string; at: string; iam: string; reach: string; stop: string };
  slots: string[];
  seq: [string, string, string, string];
  demoNote: string;
  sent: { title: string; text: string; again: string };
  footer: string;
  drawing: string;
}

export const STRINGS: Record<Lang, Strings> = {
  en: {
    locale: 'en-MY',
    label: (org, name) => `Unofficial design proposal by ${org}. Not the website of ${name}.`,
    sample: 'Sample business, invented for demonstration.',
    skip: 'Skip to content', menu: 'Menu', close: 'Close',
    nav: { services: 'Services', about: 'About', steps: 'How it works', booking: 'Get in touch', contact: 'Find us' },
    suggested: 'A suggested list. The owner confirms what is offered.', confirm: 'To be confirmed by the owner', choose: 'Choose a service',
    address: 'Address', phone: 'Phone', hours: 'Opening hours', email: 'Email', location: 'Location',
    hoursMissing: 'Opening hours, to be confirmed by the owner', addressMissing: 'Address, to be confirmed by the owner', phoneMissing: 'Phone number, to be confirmed by the owner',
    maps: 'Open in Maps', call: 'Call', whatsapp: 'WhatsApp',
    form: { service: 'Service', date: 'Day', time: 'Time', name: 'Your name', phone: 'Phone number', people: 'Number of guests', nights: 'Nights', details: 'Tell us a little more', item: 'What would you like?', area: 'Your area', times: 'Example times', want: 'I am interested in', on: 'on', at: 'in the', iam: 'My name is', reach: 'and you can reach me on', stop: '.' },
    slots: ['Morning', 'Midday', 'Afternoon', 'Evening'], seq: ['First', 'Then', 'After that', 'Last'],
    demoNote: 'This form is a demonstration. It does not send anything.',
    sent: { title: 'This is where the reply would appear', text: 'Nothing was sent. On a finished website, this request would go straight to the business.', again: 'Try it again' },
    footer: 'Artwork drawn for this proposal. Text is suggested wording for the owner to review.', drawing: 'Website proposal'
  },
  zh: {
    locale: 'zh-CN',
    label: (org, name) => `${org} 的非官方设计提案，并非 ${name} 的网站。`,
    sample: '示范商家，资料为虚构。',
    skip: '跳到内容', menu: '菜单', close: '关闭',
    nav: { services: '服务', about: '关于', steps: '流程', booking: '联系预约', contact: '地址' },
    suggested: '以上为建议内容，实际服务由店主确认。', confirm: '待店主确认', choose: '选择服务',
    address: '地址', phone: '电话', hours: '营业时间', email: '电邮', location: '地点',
    hoursMissing: '营业时间，待店主确认', addressMissing: '地址，待店主确认', phoneMissing: '电话，待店主确认',
    maps: '在地图中打开', call: '拨打电话', whatsapp: 'WhatsApp',
    form: { service: '服务项目', date: '日期', time: '时段', name: '您的姓名', phone: '电话号码', people: '人数', nights: '入住晚数', details: '简单说明您的需求', item: '想要什么？', area: '所在地区', times: '示例时段', want: '我想了解', on: '，日期', at: '，时段', iam: '。我叫', reach: '，请联系我', stop: '。' },
    slots: ['早上', '中午', '下午', '傍晚'], seq: ['首先', '然后', '接着', '最后'],
    demoNote: '此表单仅供示范，不会发送任何资料。',
    sent: { title: '回复会显示在这里', text: '没有发送任何资料。网站正式上线后，这项请求会直接送到商家手上。', again: '再试一次' },
    footer: '插图为本提案原创绘制，文案为建议内容，由店主审核。', drawing: '网站设计提案'
  },
  ms: {
    locale: 'ms-MY',
    label: (org, name) => `Cadangan reka bentuk tidak rasmi oleh ${org}. Bukan laman web ${name}.`,
    sample: 'Perniagaan contoh, direka untuk demonstrasi.',
    skip: 'Terus ke kandungan', menu: 'Menu', close: 'Tutup',
    nav: { services: 'Perkhidmatan', about: 'Tentang', steps: 'Cara kerja', booking: 'Hubungi', contact: 'Lokasi' },
    suggested: 'Senarai cadangan. Pemilik akan mengesahkan apa yang ditawarkan.', confirm: 'Untuk disahkan oleh pemilik', choose: 'Pilih perkhidmatan',
    address: 'Alamat', phone: 'Telefon', hours: 'Waktu operasi', email: 'E-mel', location: 'Lokasi',
    hoursMissing: 'Waktu operasi, untuk disahkan oleh pemilik', addressMissing: 'Alamat, untuk disahkan oleh pemilik', phoneMissing: 'Nombor telefon, untuk disahkan oleh pemilik',
    maps: 'Buka dalam Peta', call: 'Telefon', whatsapp: 'WhatsApp',
    form: { service: 'Perkhidmatan', date: 'Hari', time: 'Masa', name: 'Nama anda', phone: 'Nombor telefon', people: 'Bilangan tetamu', nights: 'Bilangan malam', details: 'Ceritakan sedikit lagi', item: 'Apa yang anda mahu?', area: 'Kawasan anda', times: 'Contoh masa', want: 'Saya berminat dengan', on: 'pada', at: 'waktu', iam: 'Nama saya', reach: 'dan boleh dihubungi di', stop: '.' },
    slots: ['Pagi', 'Tengah hari', 'Petang', 'Malam'], seq: ['Mula-mula', 'Kemudian', 'Selepas itu', 'Akhir sekali'],
    demoNote: 'Borang ini hanya demonstrasi. Tiada apa-apa dihantar.',
    sent: { title: 'Balasan akan muncul di sini', text: 'Tiada apa-apa dihantar. Pada laman web yang siap, permintaan ini terus sampai kepada perniagaan.', again: 'Cuba lagi' },
    footer: 'Ilustrasi dilukis khas untuk cadangan ini. Teks ialah cadangan untuk disemak oleh pemilik.', drawing: 'Cadangan laman web'
  }
};

export interface ModeText { cta: string; title: string; text: string; button: string; stepsTitle: string; steps: [string, string][] }
type T = [cta: string, title: string, text: string, button: string, stepsTitle: string, steps: [string, string][]];
const t = ([cta, title, text, button, stepsTitle, steps]: T): ModeText => ({ cta, title, text, button, stepsTitle, steps });

/** Words that follow from what the visitor came to do. */
export const MODE_TEXT: Record<Lang, Record<Mode, ModeText>> = {
  en: {
    appointment: t(['Request an appointment', 'Pick a day that suits you', 'Tell us what you need and when you are free. The reply confirms the time.', 'Request this time', 'How a visit works', [['Choose a day', 'Pick the service and a time of day that suits you, from your phone.'], ['Get a reply', 'The team checks the diary and confirms the exact time with you.'], ['Come in', 'Directions, parking notes and what to bring are all on one page.']]]),
    table: t(['Reserve a table', 'Save a table', 'Choose the day, the meal and how many are coming.', 'Request a table', 'From phone to table', [['Pick the day', 'Choose lunch or dinner and tell us how many are coming.'], ['Hear back', 'The restaurant confirms the table and any special requests.'], ['Sit down and eat', 'Your table is waiting. Bring an appetite.']]]),
    quote: t(['Ask for a quote', 'Tell us about the job', 'A few details are enough to start. You get a clear answer on what happens next.', 'Send the details', 'How a job runs', [['Describe the job', 'Say what you need, where, and roughly when.'], ['Agree the scope', 'You get a written quote that lists what is included and what is not.'], ['Work starts', 'You know who is coming, on which day, and who to call with questions.']]]),
    order: t(['Start an order', 'Order ahead', 'Say what you want and when you will collect it, or ask about delivery.', 'Request this order', 'How ordering works', [['Choose', 'Browse the range and pick what you want.'], ['Confirm', 'The shop checks stock and replies with the total.'], ['Collect or receive', 'Pick it up at the counter, or arrange delivery with the shop.']]]),
    stay: t(['Check a date', 'Plan your stay', 'Choose your arrival day and how many nights you have in mind.', 'Ask about these dates', 'Before you arrive', [['Pick your dates', 'Choose an arrival day and the number of nights.'], ['Get an answer', 'The host replies with the rooms that are free and the rate.'], ['Settle in', 'Arrival details and directions are in one place on your phone.']]]),
    visit: t(['Arrange a visit', 'Come and see for yourself', 'Pick a day and let us know what you would like to see.', 'Request a visit', 'What happens next', [['Pick a day', 'Choose when you would like to come.'], ['Get a reply', 'Someone confirms the time and who will meet you.'], ['Look around', 'Ask anything you like before you decide.']]]),
    enquiry: t(['Start a conversation', 'Tell us what you are working on', 'A short outline is enough. The reply tells you who can help and what they need.', 'Send the outline', 'How we would begin', [['Outline the matter', 'A few lines on what you need and any date that matters.'], ['A first conversation', 'Talk it through and agree what the work involves.'], ['A written plan', 'You see the scope, the fee and the next step before anything starts.']]])
  },
  zh: {
    appointment: t(['预约时间', '选一个方便的日子', '告诉我们您的需要和有空的时段，确认时间后会回复您。', '申请这个时段', '到访流程', [['选日期', '用手机选好项目和方便的时段。'], ['等候回复', '工作人员核对预约表，与您确认准确时间。'], ['到店', '路线、停车和需要带的东西，都在同一页。']]]),
    table: t(['预订座位', '先留一张桌子', '选好日期、餐段和人数。', '申请订位', '从手机到餐桌', [['选日子', '午餐或晚餐，告诉我们几位。'], ['等确认', '餐厅会确认座位和特别要求。'], ['坐下开吃', '桌子已经留好，记得带上好胃口。']]]),
    quote: t(['索取报价', '说说您的工程', '几句简单说明就够了，我们会清楚告诉您下一步。', '送出资料', '工作怎样进行', [['说明需要', '要做什么、在哪里、大概什么时候。'], ['确定范围', '书面报价列明包括什么、不包括什么。'], ['开始动工', '您会知道谁来、哪天来，有问题该找谁。']]]),
    order: t(['开始下单', '提前订好', '告诉我们想要什么、什么时候来取，或询问送货安排。', '申请订单', '下单流程', [['挑选', '浏览商品，选好想要的。'], ['确认', '店家核对存货，回复总额。'], ['自取或送货', '到柜台领取，或与店家安排送货。']]]),
    stay: t(['查询日期', '计划您的住宿', '选好抵达日期和打算入住的晚数。', '查询这些日期', '抵达之前', [['选日期', '选好抵达日和入住晚数。'], ['收到答复', '主人会回复可入住的房间和房价。'], ['安心入住', '入住须知和路线都在手机同一页。']]]),
    visit: t(['安排参观', '亲自来看看', '选一天，告诉我们您想看什么。', '申请参观', '接下来会怎样', [['选日子', '选一个方便过来的日子。'], ['收到回复', '我们会确认时间和接待您的人。'], ['慢慢看', '决定之前，想问什么都可以。']]]),
    enquiry: t(['开始咨询', '说说您的情况', '简单几句就可以。回复会告诉您谁能帮忙、需要准备什么。', '送出说明', '我们如何开始', [['说明事项', '几行字，写下需要和重要日期。'], ['初步沟通', '一起谈清楚，确定工作内容。'], ['书面计划', '开始之前，您会先看到范围、收费和下一步。']]])
  },
  ms: {
    appointment: t(['Minta temu janji', 'Pilih hari yang sesuai', 'Beritahu apa yang anda perlukan dan bila anda lapang. Masa akan disahkan dalam balasan.', 'Minta masa ini', 'Cara lawatan berjalan', [['Pilih hari', 'Pilih perkhidmatan dan waktu yang sesuai, terus dari telefon.'], ['Terima balasan', 'Pasukan menyemak jadual dan mengesahkan masa yang tepat.'], ['Datang', 'Arah, tempat letak kereta dan apa yang perlu dibawa ada di satu halaman.']]]),
    table: t(['Tempah meja', 'Simpan satu meja', 'Pilih hari, waktu makan dan berapa orang yang datang.', 'Minta tempahan', 'Dari telefon ke meja', [['Pilih hari', 'Makan tengah hari atau malam, dan berapa orang.'], ['Tunggu pengesahan', 'Restoran mengesahkan meja dan permintaan khas.'], ['Duduk dan makan', 'Meja anda sudah menunggu. Datang dengan perut kosong.']]]),
    quote: t(['Minta sebut harga', 'Ceritakan kerja anda', 'Beberapa butiran sudah cukup untuk bermula. Anda akan tahu langkah seterusnya.', 'Hantar butiran', 'Cara kerja berjalan', [['Terangkan kerja', 'Apa yang perlu dibuat, di mana, dan anggaran masa.'], ['Setuju skop', 'Sebut harga bertulis menyenaraikan apa yang termasuk dan tidak.'], ['Kerja bermula', 'Anda tahu siapa yang datang, hari apa, dan siapa untuk dihubungi.']]]),
    order: t(['Mula pesanan', 'Pesan lebih awal', 'Beritahu apa yang anda mahu dan bila anda akan ambil, atau tanya tentang penghantaran.', 'Minta pesanan ini', 'Cara memesan', [['Pilih', 'Lihat pilihan dan pilih yang anda mahu.'], ['Sahkan', 'Kedai menyemak stok dan membalas dengan jumlah harga.'], ['Ambil atau terima', 'Ambil di kaunter atau atur penghantaran dengan kedai.']]]),
    stay: t(['Semak tarikh', 'Rancang penginapan anda', 'Pilih hari ketibaan dan berapa malam yang dirancang.', 'Tanya tarikh ini', 'Sebelum anda tiba', [['Pilih tarikh', 'Pilih hari ketibaan dan bilangan malam.'], ['Terima jawapan', 'Tuan rumah membalas dengan bilik yang ada dan kadarnya.'], ['Berehat', 'Maklumat ketibaan dan arah ada di satu tempat pada telefon anda.']]]),
    visit: t(['Atur lawatan', 'Datang dan lihat sendiri', 'Pilih hari dan beritahu apa yang anda ingin lihat.', 'Minta lawatan', 'Apa yang berlaku seterusnya', [['Pilih hari', 'Pilih bila anda mahu datang.'], ['Terima balasan', 'Masa dan siapa yang akan menyambut anda akan disahkan.'], ['Lihat-lihat', 'Tanya apa sahaja sebelum membuat keputusan.']]]),
    enquiry: t(['Mula berbincang', 'Ceritakan urusan anda', 'Ringkasan pendek sudah cukup. Balasan akan memberitahu siapa yang boleh membantu dan apa yang diperlukan.', 'Hantar ringkasan', 'Cara kita bermula', [['Terangkan urusan', 'Beberapa baris tentang keperluan dan tarikh penting.'], ['Perbincangan awal', 'Bincang bersama dan setuju tentang kerja yang terlibat.'], ['Pelan bertulis', 'Anda melihat skop, yuran dan langkah seterusnya sebelum apa-apa bermula.']]])
  }
};
