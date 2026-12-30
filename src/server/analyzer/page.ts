import type { MobileFacts, PageFacts } from './types';

/*
 * These functions run inside the visited page. They must be self-contained: no imports, no outer variables.
 * They only read the DOM. The page is untrusted, so everything they return is clipped again by the caller.
 */

/** Installed before the page's own scripts. Records paint and layout-shift entries that cannot be read afterwards. */
export function observe() {
  // The TypeScript runner wraps named functions in a helper that does not exist in the page.
  (globalThis as unknown as Record<string, unknown>).__name ??= (f: unknown) => f;
  const s = { lcp: 0, cls: 0 };
  (globalThis as unknown as Record<string, unknown>).__scout = s;
  try {
    new PerformanceObserver((l) => {
      for (const e of l.getEntries()) s.lcp = e.startTime;
    }).observe({ type: 'largest-contentful-paint', buffered: true });
    // CLS as defined by web.dev: the worst burst of shifts, gaps under 1 s, at most 5 s long.
    let sum = 0, first = 0, last = 0;
    new PerformanceObserver((l) => {
      for (const e of l.getEntries() as (PerformanceEntry & { value: number; hadRecentInput: boolean })[]) {
        if (e.hadRecentInput) continue;
        if (sum && e.startTime - last < 1000 && e.startTime - first < 5000) sum += e.value;
        else [sum, first] = [e.value, e.startTime];
        last = e.startTime;
        s.cls = Math.max(s.cls, sum);
      }
    }).observe({ type: 'layout-shift', buffered: true });
  } catch {
    // Older engines report nothing; the metrics stay null.
  }
}

export function timings() {
  const nav = performance.getEntriesByType('navigation')[0] as PerformanceNavigationTiming | undefined;
  const fcp = performance.getEntriesByName('first-contentful-paint')[0]?.startTime ?? null;
  const s = (globalThis as unknown as { __scout?: { lcp: number; cls: number } }).__scout;
  return { ttfb: nav?.responseStart || null, load: nav?.loadEventEnd || null, fcp, lcp: s?.lcp || null, cls: s ? s.cls : null };
}

export function collectFacts(): PageFacts {
  const clip = (s: string | null | undefined, n = 300) => (s ?? '').replace(/\s+/g, ' ').trim().slice(0, n);
  const all = <E extends Element = HTMLElement>(q: string, max = 1500) => [...document.querySelectorAll<E>(q)].slice(0, max);
  const meta = (k: string) => clip(document.querySelector(`meta[name="${k}" i], meta[property="${k}" i]`)?.getAttribute('content'), 600);
  const visible = (e: Element) => {
    const r = e.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && getComputedStyle(e).visibility !== 'hidden';
  };
  const top = (e: Element) => Math.round(e.getBoundingClientRect().top + scrollY);
  const label = (e: Element) => clip((e as HTMLElement).innerText || e.getAttribute('aria-label') || e.getAttribute('title') || (e as HTMLInputElement).value || e.querySelector('img')?.alt, 120);
  const bodyText = document.body?.innerText ?? '';

  const fonts = new Set<string>();
  for (const e of all('body *', 4000)) {
    if (![...e.childNodes].some((n) => n.nodeType === 3 && n.textContent!.trim().length > 1) || !visible(e)) continue;
    const f = getComputedStyle(e).fontFamily.split(',')[0]!.replace(/["']/g, '').trim();
    if (f && !/icon|awesome|glyph|dashicons|symbol|emoji/i.test(f)) fonts.add(f.toLowerCase());
  }
  const navs = all<HTMLAnchorElement>('nav a[href], [role=navigation] a[href], header a[href], [id*=menu i] a[href], [class*=menu i] a[href], [class*=navbar i] a[href]');
  const topTables = all<HTMLTableElement>('table').filter((t) => !t.parentElement?.closest('table'));
  const jq = (window as unknown as { jQuery?: { fn?: { jquery?: unknown } } }).jQuery?.fn?.jquery;
  const ld = all<HTMLScriptElement>('script[type="application/ld+json"]', 20).flatMap((s) => [...(s.textContent ?? '').matchAll(/"@type"\s*:\s*"([\w:/.]+)"/g)].map((m) => m[1]!));
  const forms = all<HTMLFormElement>('form', 30).map((f) => {
    const fields = [...f.querySelectorAll<HTMLInputElement>('input, select, textarea')].filter((x) => !['hidden', 'submit', 'button', 'image', 'reset'].includes(x.type));
    const hints = fields.map((x) => `${x.type} ${x.name} ${x.placeholder ?? ''} ${x.getAttribute('aria-label') ?? ''}`).join(' ');
    return {
      action: clip(f.action?.toString(), 300), text: clip(`${f.innerText} ${hints} ${[...f.querySelectorAll<HTMLInputElement>('input[type=submit]')].map((x) => x.value).join(' ')}`, 600), fields: fields.length,
      textarea: !!f.querySelector('textarea'), password: !!f.querySelector('input[type=password]'), email: !!f.querySelector('input[type=email], input[name*=email i]'),
      date: !!f.querySelector('input[type=date], input[type=time], input[type=datetime-local], input[name*=date i], input[class*=datepicker i], input[placeholder*=date i]'),
      search: f.getAttribute('role') === 'search' || !!f.querySelector('input[type=search]') || (fields.length === 1 && /\b(q|s|search|cari)\b/i.test(fields[0]!.name))
    };
  });
  return {
    title: clip(document.title), description: meta('description'), lang: clip(document.documentElement.lang, 20), h1: all('h1', 10).filter(visible).map((e) => clip(e.innerText)),
    og: ['og:title', 'og:description', 'og:image'].filter((k) => meta(k)), siteName: meta('og:site_name'), jsonLd: [...new Set(ld)].slice(0, 20),
    viewport: document.querySelector('meta[name=viewport i]')?.getAttribute('content')?.slice(0, 200) ?? null, generator: meta('generator'), quirks: document.compatMode === 'BackCompat',
    text: bodyText.slice(0, 60_000), textLength: bodyText.trim().length,
    links: all<HTMLAnchorElement>('a[href]', 800).map((a) => ({ href: a.href.slice(0, 800), text: label(a), top: top(a), visible: visible(a) })),
    buttons: all('button, [role=button], input[type=submit], input[type=button]', 300).map((b) => ({ text: label(b), top: top(b), visible: visible(b) })),
    forms, passwordFields: all('input[type=password]', 5).filter(visible).length,
    navLinks: new Set(navs.map((a) => a.href)).size, navLandmark: !!document.querySelector('nav, [role=navigation]'),
    scripts: [...all<HTMLScriptElement>('script[src]', 300).map((s) => s.src), ...all<HTMLLinkElement>('link[href]', 200).map((s) => s.href), ...all<HTMLImageElement>('img[src]', 150).map((s) => s.src)].filter((u) => /^https?:/.test(u)).map((u) => u.slice(0, 400)),
    frames: all<HTMLIFrameElement>('iframe[src]', 40).map((f) => f.src.slice(0, 600)),
    images: { total: all('img', 2000).length, missingAlt: all('img:not([alt])', 2000).filter((i) => !i.closest('[aria-hidden=true]') && !/^(presentation|none)$/.test(i.getAttribute('role') ?? '')).length },
    fonts: [...fonts].slice(0, 30), hreflang: all<HTMLLinkElement>('link[rel=alternate][hreflang]', 40).map((l) => l.hreflang.toLowerCase().slice(0, 12)), jquery: typeof jq === 'string' ? jq.slice(0, 20) : '',
    // Chat widgets often keep the number in a data attribute or script instead of a link.
    whatsappRefs: [...new Set([...document.documentElement.outerHTML.slice(0, 1_500_000).matchAll(/(?:wa\.me\/|api\.whatsapp\.com\/send\/?\?phone=|wasap\.my\/)\+?(\d{8,15})/g)].map((m) => m[1]!))].slice(0, 6),
    legacy: {
      flash: all('embed[src*=".swf"], object[data*=".swf"], object[classid*="D27CDB6E" i]').length, frameset: all('frameset').length, fontTags: all('font').length, marquee: all('marquee, blink').length, center: all('center').length,
      tables: topTables.length, nestedTables: all('table table').length, textInTables: bodyText.length ? topTables.reduce((n, t) => n + t.innerText.length, 0) / bodyText.length : 0
    }
  };
}

export function collectMobile(): MobileFacts {
  const root = document.scrollingElement ?? document.documentElement;
  const hides = [document.documentElement, document.body].some((e) => e && /hidden|clip/.test(getComputedStyle(e).overflowX));
  const vv = window.visualViewport;
  const layoutWidth = document.documentElement.clientWidth;
  // A page without a viewport tag is laid out about 980 px wide and shrunk. Sizes are judged as the visitor sees them.
  const scale = Math.min(1, screen.width / Math.max(layoutWidth, (vv?.width ?? 0) * (vv?.scale ?? 1), 1));
  const out = { total: 0, small: 0 };
  for (const e of [...document.querySelectorAll<HTMLElement>('a[href], button, input:not([type=hidden]), select, textarea, [role=button]')].slice(0, 600)) {
    const r = e.getBoundingClientRect();
    const st = getComputedStyle(e);
    if (r.width < 1 || r.height < 1 || st.visibility === 'hidden' || st.opacity === '0' || r.right < 0 || r.left > layoutWidth) continue;
    // WCAG 2.5.8 leaves out links inside a sentence.
    if (e.tagName === 'A' && st.display === 'inline' && (e.parentElement?.innerText.length ?? 0) > (e.innerText?.length ?? 0) + 25) continue;
    out.total++;
    // An inline link is as easy to hit as the image or block inside it.
    const inner = [...e.children].map((c) => c.getBoundingClientRect());
    if (Math.max(r.height, ...inner.map((c) => c.height)) * scale < 24 || Math.max(r.width, ...inner.map((c) => c.width)) * scale < 24) out.small++;
  }
  let chars = 0, small = 0;
  const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let n = walk.nextNode(), i = 0; n && i < 6000; n = walk.nextNode(), i++) {
    const t = n.textContent!.trim().length;
    const p = n.parentElement;
    if (!t || !p || /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(p.tagName) || !p.getClientRects().length) continue;
    chars += t;
    if (parseFloat(getComputedStyle(p).fontSize) * scale < 12) small += t;
  }
  return { scrollWidth: root.scrollWidth, layoutWidth, sideScroll: hides ? 0 : Math.max(0, root.scrollWidth - root.clientWidth), scale, targets: out, textChars: chars, smallTextChars: small };
}
