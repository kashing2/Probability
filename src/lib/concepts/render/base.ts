import { motifFor, OBJECTS } from '../art/objects';
import type { Direction, Palette } from '../directions';
import type { ConceptContent, ConceptFacts, Lang, SectionId } from '../schema';
import { STRINGS, type Strings } from '../strings';

export interface Ctx {
  c: ConceptContent;
  f: ConceptFacts;
  lang: Lang;
  s: Strings;
  dir: Direction;
  pal: Palette;
  org: string;
  /** Artwork ids: main object and two props. */
  art: [string, string, string];
  /** Small deterministic choices, the same for a business every time. */
  pick: (key: string, n: number) => number;
}
export interface Layout {
  css: (x: Ctx) => string;
  header: (x: Ctx) => string;
  hero: (x: Ctx) => string;
  sections: Record<SectionId, (x: Ctx) => string>;
  contact: (x: Ctx) => string;
}

export const esc = (s: string) => s.replace(/[&<>"'`]/g, (c) => `&#${c.charCodeAt(0)};`);
/** Escaped text. [[Placeholders]] become visibly marked, so nobody mistakes them for facts. */
export const tx = (s: string) => esc(s).replace(/\[\[([\s\S]*?)\]\]/g, '<span class="tbc">$1</span>');
export const tbc = (s: string) => `<span class="tbc">${esc(s)}</span>`;

const hash = (s: string) => {
  let h = 2166136261;
  for (const ch of s) h = Math.imul(h ^ ch.codePointAt(0)!, 16777619);
  return h >>> 0;
};
export function context(c: ConceptContent, f: ConceptFacts, o: { lang: Lang; dir: Direction; pal: Palette; org: string }): Ctx {
  return { c, f, ...o, s: STRINGS[o.lang], art: motifFor(c.art), pick: (key, n) => hash(`${f.id}:${key}`) % n };
}

/** Places an object from the library as a nested drawing. */
export const obj = (id: string, x: number, y: number, size: number, attrs = '') => `<svg x="${x}" y="${y}" width="${size}" height="${size}" viewBox="0 0 400 400" overflow="visible" ${attrs}>${OBJECTS[id] ?? ''}</svg>`;
export const svg = (w: number, h: number, body: string, o: { cls?: string; fit?: string } = {}) =>
  `<svg class="${o.cls ?? 'pic'}" viewBox="0 0 ${w} ${h}" preserveAspectRatio="${o.fit ?? 'xMidYMid slice'}" aria-hidden="true" focusable="false">${body}</svg>`;

/** Rough width of a line in ems, wide enough for CJK. Used to size names on drawn signs and to pick heading sizes. */
export const ems = (s: string) => [...s].reduce((n, ch) => n + (/[\u2e80-\uffef]/.test(ch) ? 1 : /[A-Z@&%mwMW]/.test(ch) ? 0.68 : /[ilj.,'’ ]/.test(ch) ? 0.3 : 0.55), 0);
/** s, m or l by visual length, as a class that each layout maps to a type size. */
export const len = (s: string, m = 14, l = 22) => (ems(s) > l ? 'len-l' : ems(s) > m ? 'len-m' : 'len-s');
/** Splits a name into at most `max` balanced lines for a drawn sign. */
export function lines(name: string, max = 2): string[] {
  const words = /\s/.test(name) ? name.split(/\s+/) : [name];
  if (words.length === 1 || max === 1 || ems(name) < 9) return [name];
  let best = [name];
  let score = Infinity;
  for (let i = 1; i < words.length; i++) {
    const pair = [words.slice(0, i).join(' '), words.slice(i).join(' ')];
    const w = Math.max(...pair.map(ems));
    if (w < score) [best, score] = [pair, w];
  }
  return best;
}

export const phoneHref = (p: string) => `tel:${p.replace(/[^+\d]/g, '')}`;
export const safeUrl = (u: string | null) => (u && /^https:\/\//.test(u) ? u : null);
export const mapsUrl = (f: ConceptFacts) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent([f.name, f.address, f.city].filter(Boolean).join(', '))}`;
export const placeOf = (f: ConceptFacts) => [...new Set([f.city, f.state].filter(Boolean))].join(', ');
export const ext = 'target="_blank" rel="noopener noreferrer"';

/** The record's address, phone and hours. What the record lacks is shown as a gap for the owner to fill. */
export function facts(x: Ctx): { key: 'address' | 'phone' | 'hours'; label: string; html: string }[] {
  const { f, s } = x;
  const has = (a: string, city: string) => new RegExp(`(^|[,\\d]\\s*)${city.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?=$|[\\s,.])(?!\\s*\\d)`, 'i').test(a);
  const addr = f.address && f.city && !has(f.address, f.city) ? `${f.address}, ${f.city}` : (f.address ?? (placeOf(f) || null));
  return [
    { key: 'address', label: s.address, html: addr ? esc(addr) : tbc(s.addressMissing) },
    { key: 'phone', label: s.phone, html: f.phone ? `<a href="${phoneHref(f.phone)}">${esc(f.phone)}</a>` : tbc(s.phoneMissing) },
    { key: 'hours', label: s.hours, html: f.hours ? esc(f.hours).replace(/\n/g, '<br>') : tbc(s.hoursMissing) }
  ];
}
/** Buttons that act on facts: directions, call, WhatsApp. Only the ones the record supports. */
export function actions(x: Ctx, cls = 'btn2') {
  const { f, s } = x;
  const wa = safeUrl(f.whatsapp);
  return [
    f.address || f.city ? `<a class="${cls}" href="${esc(mapsUrl(f))}" ${ext}>${esc(s.maps)}</a>` : '',
    f.phone ? `<a class="${cls}" href="${phoneHref(f.phone)}">${esc(s.call)}</a>` : '',
    wa ? `<a class="${cls}" href="${esc(wa)}" ${ext}>${esc(s.whatsapp)}</a>` : ''
  ].join('');
}

const NAV_ORDER: SectionId[] = ['services', 'about', 'steps', 'booking'];
export const navLinks = (x: Ctx, skip: string[] = []) =>
  [...NAV_ORDER.filter((id) => x.c.order.includes(id) && !skip.includes(id)), 'contact' as const].map((id) => `<a href="#${id}">${esc(x.s.nav[id])}</a>`).join('');
export const menuButton = (x: Ctx) => `<button class="mb" type="button" aria-expanded="false" aria-controls="nav" data-open="${esc(x.s.menu)}" data-close="${esc(x.s.close)}">${esc(x.s.menu)}</button>`;
/** Where the main button leads: the form, or contact when the form is hidden. */
export const goal = (x: Ctx) => (x.c.order.includes('booking') ? '#booking' : '#contact');
export const moreHref = (x: Ctx) => `#${x.c.order.find((o) => o !== 'booking') ?? 'contact'}`;

/* ---------- demonstration form ---------- */
type Control = 'service' | 'day' | 'slot' | 'people' | 'nights' | 'area' | 'details' | 'name' | 'phone';
const FIELDS: Record<ConceptContent['mode'], Control[]> = {
  appointment: ['service', 'day', 'slot', 'name', 'phone'],
  table: ['day', 'slot', 'people', 'name', 'phone'],
  quote: ['service', 'area', 'details', 'name', 'phone'],
  order: ['service', 'details', 'day', 'name', 'phone'],
  stay: ['service', 'day', 'nights', 'name', 'phone'],
  visit: ['service', 'day', 'slot', 'name', 'phone'],
  enquiry: ['service', 'details', 'name', 'phone']
};
const stepper = (id: string, label: string, value: number) =>
  `<div class="fd stp"><label for="${id}">${esc(label)}</label><span><button type="button" data-step="-1" aria-label="${esc(label)} -">&minus;</button><input id="${id}" name="${id}" inputmode="numeric" value="${value}" readonly><button type="button" data-step="1" aria-label="${esc(label)} +">+</button></span></div>`;
export const serviceSelect = (x: Ctx, id: string) => `<select id="${id}" name="${id}"><option value="">${esc(x.s.choose)}</option>${x.c.services.items.map((i) => `<option>${esc(i.name.replace(/[[\]]/g, ''))}</option>`).join('')}</select>`;
export function control(x: Ctx, k: Control): string {
  const { s } = x;
  const input = (id: string, label: string, attrs = '') => `<div class="fd ${id}"><label for="f-${id}">${esc(label)}</label><input id="f-${id}" name="${id}" ${attrs}></div>`;
  switch (k) {
    case 'service':
      return `<div class="fd wide"><label for="f-service">${esc(x.c.mode === 'order' ? s.form.item : s.form.service)}</label>${serviceSelect(x, 'f-service')}</div>`;
    case 'day':
      return `<fieldset class="fd wide"><legend>${esc(s.form.date)}</legend><div class="days" data-locale="${s.locale}"><input type="date" name="day" aria-label="${esc(s.form.date)}"></div></fieldset>`;
    case 'slot':
      return `<fieldset class="fd wide"><legend>${esc(s.form.time)} <small>${esc(s.form.times)}</small></legend><div class="slots">${s.slots.map((t, i) => `<label><input type="radio" name="slot" value="${esc(t)}"${i === 0 ? ' checked' : ''}><span>${esc(t)}</span></label>`).join('')}</div></fieldset>`;
    case 'people':
      return stepper('people', s.form.people, 2);
    case 'nights':
      return stepper('nights', s.form.nights, 1);
    case 'area':
      return input('area', s.form.area, 'autocomplete="off"');
    case 'details':
      return `<div class="fd wide"><label for="f-details">${esc(s.form.details)}</label><textarea id="f-details" name="details" rows="3"></textarea></div>`;
    case 'name':
      return input('name', s.form.name, 'autocomplete="off"');
    case 'phone':
      return input('phone', s.form.phone, 'inputmode="tel" autocomplete="off"');
  }
}
/** Interactive but inert: the script stops the submission and says so. Without the script the form has no action to send to. */
export const demoForm = (x: Ctx, inner?: string) =>
  `<div class="demo"><form data-demo novalidate autocomplete="off">${inner ?? `<div class="fields">${FIELDS[x.c.mode].map((k) => control(x, k)).join('')}</div>`}<div class="send"><button class="btn" type="submit">${esc(x.c.booking.button)}</button><p class="note">${esc(x.s.demoNote)}</p></div></form><div class="sent" role="status" tabindex="-1" hidden><h3>${esc(x.s.sent.title)}</h3><p>${esc(x.s.sent.text)}</p><button class="btn2" type="button" data-again>${esc(x.s.sent.again)}</button></div></div>`;

/* ---------- shared page parts ---------- */
/** The sentence every page must carry. A name that already ends in a full stop does not get a second one. */
export const proposalLabel = (x: Ctx) => x.s.label(x.org, x.f.name).replace(/\.\.$/, '.');
export const colophon = (x: Ctx) => `<p class="colophon">${esc(proposalLabel(x))} ${esc(x.s.footer)}${x.f.isSample ? ` ${esc(x.s.sample)}` : ''}</p>`;

export function baseCss({ dir, pal }: Ctx) {
  return `:root{--bg:${pal.bg};--ink:${pal.ink};--muted:${pal.muted};--field:${pal.field};--on-field:${pal.onField};--accent:${pal.accent};--on-accent:${pal.onAccent};--a:${pal.a};--b:${pal.b};--c:${pal.c};--p:${pal.p};--d:${pal.d};--disp:${dir.display};--body:${dir.body};--gut:max(clamp(20px,5vw,80px),calc((100vw - 1420px)/2))}
*,*::before,*::after{box-sizing:border-box;min-width:0}
html{scroll-behavior:smooth;-webkit-text-size-adjust:100%;scroll-padding-top:24px}
body{margin:0;background:var(--bg);color:var(--ink);font:400 17px/1.6 var(--body);-webkit-font-smoothing:antialiased;overflow-x:clip}
h1,h2,h3,p,dl,dd,ol,ul,figure,fieldset{margin:0;padding:0;border:0}ol,ul{list-style:none}
h1,h2,h3{font-family:var(--disp);font-weight:400;text-wrap:balance;overflow-wrap:break-word}p{text-wrap:pretty;overflow-wrap:break-word}
a{color:inherit;text-underline-offset:.2em;text-decoration-thickness:1px}button,input,select,textarea{font:inherit;color:inherit}button{cursor:pointer}
input,select,textarea{border-radius:0;width:100%}select{appearance:none;background-image:linear-gradient(45deg,transparent 50%,currentColor 50%),linear-gradient(-45deg,transparent 50%,currentColor 50%);background-position:right 19px top 50%,right 13px top 50%;background-size:6px 6px;background-repeat:no-repeat;padding-right:36px!important}select option{color:#111;background:#fff}
:focus-visible{outline:3px solid currentColor;outline-offset:3px}
svg{display:block}.pic{width:100%;height:100%}.defs{position:absolute;width:0;height:0}
.a{fill:var(--a)}.b{fill:var(--b)}.c{fill:var(--c)}.p{fill:var(--p)}.d{fill:var(--d)}.s{fill:var(--d);opacity:.2}.h{fill:#fff;opacity:.3}
.l,.w,.la,.lb,.lc{fill:none;stroke-linecap:round;stroke-linejoin:round}.l{stroke:var(--d)}.w{stroke:var(--p)}.la{stroke:var(--a)}.lb{stroke:var(--b)}.lc{stroke:var(--c)}
.tbc{border-bottom:2px dotted currentColor;padding-bottom:1px;font-style:normal}
.skip{position:absolute;left:-999px;top:8px;z-index:60;background:#111;color:#fff;padding:10px 16px}.skip:focus{left:8px}
.wrap{padding-inline:var(--gut)}
.btn,.btn2{display:inline-flex;align-items:center;justify-content:center;min-height:48px;text-decoration:none;text-align:center;white-space:nowrap;min-width:max-content;border:0;cursor:pointer}.btn2{background:none}
.fields{display:grid;grid-template-columns:1fr 1fr;gap:22px 24px}.wide{grid-column:1/-1}.fd label,.fd legend{display:block;margin-bottom:8px}.fd input,.fd select,.fd textarea{min-height:48px}.fd textarea{min-height:96px;resize:vertical}legend small{opacity:.75;font-size:.85em;margin-left:.5em}
.days{display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:8px}.days>input{grid-column:1/-1}.slots{display:flex;flex-wrap:wrap;gap:8px}
.days label,.slots label{position:relative;display:block;margin:0;cursor:pointer}.days input[type=radio],.slots input{position:absolute;inset:0;margin:0;opacity:0;min-height:0;height:100%;cursor:pointer}
.days span,.slots span{display:flex;flex-direction:column;align-items:center;justify-content:center;min-height:48px;padding:8px 4px;text-align:center;line-height:1.2}.slots span{padding-inline:18px}.days i{font-style:normal;font-size:13px}.days b{font-weight:inherit;font-size:19px}
.days input:focus-visible+span,.slots input:focus-visible+span{outline:3px solid currentColor;outline-offset:2px}
.stp span{display:grid;grid-template-columns:48px 1fr 48px}.stp input{text-align:center;pointer-events:none}.stp button{border:0;background:transparent;font-size:22px;min-height:48px}
.send{margin-top:28px;display:flex;flex-wrap:wrap;align-items:center;gap:14px 22px}.note{font-size:14px;max-width:34ch;line-height:1.45}.sent h3{margin-bottom:12px}.sent:lang(zh) h3,:lang(zh) .sent h3{font-size:clamp(26px,3vw,38px)}.sent p{margin-bottom:20px;max-width:46ch}.sent:focus{outline:none}[hidden]{display:none!important}
.colophon{font-size:13px;line-height:1.5;max-width:90ch}
.label{position:sticky;bottom:0;z-index:50;background:#101010;color:#fff;font:500 13px/1.4 system-ui,-apple-system,'Segoe UI',Roboto,'PingFang SC','Noto Sans CJK SC',sans-serif;padding:9px 16px calc(9px + env(safe-area-inset-bottom,0px));text-align:center;overflow-wrap:anywhere}
.mb{display:none;flex:none;min-height:44px;background:none;border:0;padding:0 2px}
@media(max-width:860px){.mb{display:inline-flex;align-items:center;position:relative;z-index:41}
#nav:not(.open){display:none!important}#nav.open{display:flex!important;flex-direction:column;align-items:flex-start!important;justify-content:center;gap:8px!important;position:fixed;inset:0;z-index:40;background:var(--bg);color:var(--ink);padding:88px var(--gut)}#nav.open a{font:400 34px/1.35 var(--disp)!important;padding:4px 0!important;background:none!important;color:inherit!important;border:0!important;min-height:0;text-decoration:none}
.nav-open{overflow:hidden}.nav-open header{z-index:45!important}}
@media(max-width:560px){.fields{grid-template-columns:1fr}.days{grid-template-columns:repeat(4,minmax(0,1fr))}.days label:nth-child(n+5){display:none}.send .btn{width:100%}}
:lang(zh) :is(h1,h2,h3,summary){line-break:strict;word-break:keep-all;overflow-wrap:anywhere;letter-spacing:0!important;text-transform:none}
@media(prefers-reduced-motion:reduce){*,*::before,*::after{transition:none!important;animation:none!important}html{scroll-behavior:auto}}`;
}

/**
 * Mobile menu, day picker, steppers and the inert form. `preview` adds one-way messages so the editor can keep its place
 * when the page is rendered again. Nothing here talks to a server.
 */
export const script = (preview: boolean) => `(()=>{const d=document,$=(s,r=d)=>[...r.querySelectorAll(s)];
const mb=d.querySelector('.mb'),nav=d.getElementById('nav');const menu=o=>{nav.classList.toggle('open',o);d.documentElement.classList.toggle('nav-open',o);mb.setAttribute('aria-expanded',o);mb.textContent=o?mb.dataset.close:mb.dataset.open};
if(mb&&nav){mb.onclick=()=>menu(!nav.classList.contains('open'));nav.onclick=e=>{if(e.target.closest('a'))menu(false)};d.addEventListener('keydown',e=>{if(e.key==='Escape'&&nav.classList.contains('open')){menu(false);mb.focus()}})}
$('.days').forEach(el=>{const L=el.dataset.locale,t=new Date();el.textContent='';for(let i=1;i<8;i++){const x=new Date(t.getFullYear(),t.getMonth(),t.getDate()+i),l=d.createElement('label'),n=d.createElement('input'),s=d.createElement('span'),a=d.createElement('i'),b=d.createElement('b');n.type='radio';n.name='day';n.checked=i===2;n.value=x.toDateString();a.textContent=x.toLocaleDateString(L,{weekday:'short'});b.textContent=x.getDate();s.append(a,b);l.append(n,s);el.append(l)}});
$('select[data-days]').forEach(el=>{const t=new Date();el.textContent='';for(let i=1;i<15;i++){const x=new Date(t.getFullYear(),t.getMonth(),t.getDate()+i);el.add(new Option(x.toLocaleDateString(el.dataset.days,{weekday:'long',day:'numeric',month:'long'})))}});
$('[data-step]').forEach(b=>b.onclick=()=>{const i=b.parentNode.querySelector('input');i.value=Math.min(20,Math.max(1,+i.value+ +b.dataset.step))});
$('form[data-demo]').forEach(f=>{const s=f.parentNode.querySelector('.sent');f.addEventListener('submit',e=>{e.preventDefault();f.hidden=true;s.hidden=false;s.focus()});s.querySelector('[data-again]').onclick=()=>{s.hidden=true;f.hidden=false}});
$('form[data-jump]').forEach(f=>f.addEventListener('submit',e=>{e.preventDefault();const v=f.querySelector('select'),t=d.getElementById('f-service');if(v&&t)t.selectedIndex=v.selectedIndex;const to=d.querySelector(f.dataset.jump);if(to)to.scrollIntoView()}));
${preview ? `if(parent!==window){const y=+(location.hash.match(/y=(\\d+)/)||[])[1];if(y)scrollTo({top:y,behavior:'instant'});let q;addEventListener('scroll',()=>{clearTimeout(q);q=setTimeout(()=>parent.postMessage({concept:'scroll',y:Math.round(scrollY)},'*'),80)},{passive:true});addEventListener('message',e=>{if(e.source===parent&&e.data&&typeof e.data.section==='string'){const t=d.getElementById(e.data.section);if(t)t.scrollIntoView()}})}` : ''}})();`;
