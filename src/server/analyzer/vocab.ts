/** Words and services the analyser recognises. Kept apart from the logic so a salesperson's correction is a one-line change. */

export const BOOKING_PROVIDERS: [RegExp, string][] = ([
  ['calendly.com', 'Calendly'], ['cal.com', 'Cal.com'], ['setmore.com', 'Setmore'], ['simplybook.*', 'SimplyBook'], ['acuityscheduling.com', 'Acuity'], ['as.me', 'Acuity'], ['fresha.com', 'Fresha'],
  ['mindbodyonline.com', 'Mindbody'], ['booksy.com', 'Booksy'], ['youcanbook.me', 'YouCanBookMe'], ['picktime.com', 'Picktime'], ['vagaro.com', 'Vagaro'], ['zcal.co', 'Zcal'], ['tidycal.com', 'TidyCal'],
  ['opentable.*', 'OpenTable'], ['chope.co', 'Chope'], ['tableapp.com', 'TABLEAPP'], ['eatigo.com', 'eatigo'], ['quandoo.*', 'Quandoo'], ['inline.app', 'inline'], ['sevenrooms.com', 'SevenRooms'], ['umai.io', 'UMAI'],
  ['letsumai.com', 'UMAI'], ['doctoroncall.com.my', 'DoctorOnCall'], ['bookdoc.com', 'BookDoc'], ['encoremed.io', 'Encoremed'], ['zohobookings.com', 'Zoho Bookings'], ['bookwithm.com', 'Microsoft Bookings'],
  ['rezeve.*', 'Rezeve'], ['appointy.com', 'Appointy'], ['resdiary.com', 'ResDiary'], ['cloudbeds.com', 'Cloudbeds'], ['softinn.*', 'Softinn'],
  ['booking.com', 'Booking.com'], ['agoda.com', 'Agoda'], ['airbnb.*', 'Airbnb'], ['traveloka.com', 'Traveloka'], ['trip.com', 'Trip.com']
] as const).map(([d, n]) => [new RegExp(`(^|\\.)${d.replace(/\./g, '\\.').replace('\\.*', '\\.[a-z.]{2,8}')}$`), n]);

export const MARKETPLACES: [RegExp, string][] = [
  [/(^|\.)shopee\.[a-z.]{2,8}$/, 'Shopee'], [/(^|\.)lazada\.[a-z.]{2,8}$/, 'Lazada'], [/(^|\.)foodpanda\.[a-z.]{2,8}$/, 'foodpanda'], [/(^|\.)(food\.)?grab\.com$/, 'GrabFood'],
  [/(^|\.)shop\.tiktok\.com$/, 'TikTok Shop'], [/(^|\.)zalora\.[a-z.]{2,8}$/, 'Zalora'], [/(^|\.)pgmall\.my$/, 'PG Mall']
];

/** "Facebook", "bookkeeping" and "e-book" must not count, so English words need boundaries. */
export const BOOKING_WORDS =
  /(?<![-\w])(book\s?(now|online|here|today|a|an|your|us|appointments?|tables?|rooms?|slots?|consultations?|sessions?|visits?|service)|bookings?|reserve\s(now|a|your|online|tables?)|reservations?|(make|schedule|request|set|get)\s(an?\s|your\s)?(appointments?|visit|consultation)|appointments?)(?![-\w])|\b(tempah(an)?|buat\s(temu\s?janji|janji\stemu)|temu\s?janji|janji\stemu)\b|预约|預約|预订|預訂|预定|預定|订位|訂位|订座|訂座|订房|訂房|挂号|掛號/i;

/** Clear signs that goods can be bought on the page itself. */
export const CART_WORDS = /\b(add to (cart|bag|basket)|(shopping )?cart|view (cart|bag)|check\s?out|my (bag|cart)|troli|tambah ke (troli|bakul)|bakul)\b|加入购物车|加入購物車|购物车|購物車|结账|結賬|结算/i;
/** Says "shop" but does not prove a checkout. */
export const SHOP_WORDS = /\b(shop now|buy now|order (now|online)|online (store|shop)|e-?store|beli (sekarang|online|dalam talian)|kedai online|pesan sekarang)\b|立即购买|立即購買|网上商店|網上商店|网店|在线订购/i;

/** Single words count only when they are the whole label: "Your price. Your call." is a headline, not a button that calls. */
export const CTA_WORDS =
  /^(call|contact|register|join|subscribe|order|enquire)[\s!.→>]*$|\b(contact us|call (us|now|today)|whats?app|chat (with|to) us|message us|enquir(e|y)|inquir(e|y)|get (a |your |free )*(quote|quotation|estimate|started|in touch)|request (a |an )?(quote|demo|callback)|free (quote|consultation|trial|estimate)|order (now|online)|buy now|shop now|sign up|register now|join (us|now)|get (early )?access|download( the)?( app)?|hubungi( kami)?|dapatkan|beli sekarang|daftar( sekarang)?|sebut ?harga|pesan sekarang)\b|联系|聯絡|聯繫|咨询|諮詢|立即|报名|報名|购买|購買|询价|詢價/i;

export const CONTACT_PAGE = /\b(contact|enquir(y|e)|get in touch|hubungi|reach us)\b|联系|聯絡|聯繫/i;

const TECH: [string, RegExp][] = [
  ['WordPress', /\/wp-(content|includes)\//], ['Elementor', /\/plugins\/elementor/], ['WooCommerce', /\/plugins\/woocommerce/], ['Divi', /\/themes\/divi/i], ['Shopify', /cdn\.shopify\.com|\/cdn\/shop\//], ['Wix', /(wixstatic|parastorage)\.com/],
  ['Squarespace', /squarespace(-cdn)?\.com/], ['Webflow', /webflow(\.com|\.js)|website-files\.com/], ['Weebly', /(weebly|editmysite)\.com/], ['EasyStore', /easystore\.(co|pink|blue)/], ['SiteGiant', /sitegiant/i], ['Joomla', /\/media\/jui\/|\/components\/com_/], ['Drupal', /\/sites\/(default|all)\/|drupal\.js/],
  ['Magento', /\/static\/version\d+\/frontend\/|mage\/cookies/], ['OpenCart', /catalog\/view\/(javascript|theme)/], ['PrestaShop', /prestashop/i], ['GoDaddy Website Builder', /img1\.wsimg\.com/], ['Blogger', /blogblog\.com|blogger\.com\/static/], ['Google Sites', /sites\.google\.com|gstatic\.com\/atari/],
  ['Next.js', /\/_next\/static\//], ['Nuxt', /\/_nuxt\//], ['Framer', /framerusercontent\.com/], ['Bootstrap', /bootstrap(\.bundle)?(\.min)?\.(js|css)/i], ['Google Analytics', /googletagmanager\.com\/gtag|google-analytics\.com/], ['Google Tag Manager', /googletagmanager\.com\/gtm/],
  ['Meta Pixel', /connect\.facebook\.net/], ['TikTok Pixel', /analytics\.tiktok\.com/], ['reCAPTCHA', /recaptcha/], ['Google Maps', /google\.com\/maps|maps\.googleapis/], ['Tawk.to', /tawk\.to/], ['Stripe', /js\.stripe\.com/]
];
export const technologies = (urls: string[], generator: string, jquery: string): string[] => {
  const out = new Set(TECH.filter(([, r]) => urls.some((u) => r.test(u))).map(([n]) => n));
  const gen = /^(WordPress|Joomla|Drupal|Wix|Shopify|Webflow|Weebly|Blogger|PrestaShop|Hugo|Jekyll|Ghost|Framer|Microsoft FrontPage|Adobe Muse|Site Kit|WooCommerce)/i.exec(generator)?.[1];
  if (gen) out.add([...out].find((x) => x.toLowerCase() === gen.toLowerCase()) ?? gen);
  if (jquery) out.add(`jQuery ${jquery}`);
  return [...out];
};
/** Platforms with a built-in cart. Finding one is not proof that the shop is switched on, so a cart link is still needed. */
export const STORE_PLATFORMS = ['Shopify', 'WooCommerce', 'EasyStore', 'SiteGiant', 'Magento', 'OpenCart', 'PrestaShop'];
