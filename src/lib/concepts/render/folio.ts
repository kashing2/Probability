import { actions, colophon, demoForm, esc, facts, goal, len, menuButton, moreHref, navLinks, obj, placeOf, svg, tx, type Ctx, type Layout } from './base';

/** Stands an object with its base on a line, with a long shadow falling away from the window. */
const stand = (id: string, cx: number, base: number, size: number) => {
  const k = size / 400;
  return `<path class="s" d="M${cx - 95 * k} ${base}L${cx + 105 * k} ${base}L${cx + 330 * k} ${base - 62 * k}L${cx + 150 * k} ${base - 62 * k}Z"/>${obj(id, cx - size / 2, base - 0.9 * size, size)}`;
};
/** Still life by a window: wall, slanted light, table, three objects from the trade. */
function stillLife(x: Ctx) {
  const [main, second, third] = x.art;
  const flip = x.pick('mirror', 2) === 1;
  const [mx, sx, tx2] = flip ? [540, 250, 800] : [400, 720, 130];
  const pane = (i: number, j: number) => `<path fill="#fff" opacity=".5" d="M${120 + i * 176 + j * 60} ${60 + j * 214}h152l56 190h-152z"/>`;
  return svg(940, 1040, `<rect width="940" height="1040" fill="var(--field)"/><path fill="var(--p)" opacity=".35" d="M0 0H940V160L0 420Z"/>${[0, 1, 2].map((i) => [0, 1].map((j) => pane(i, j)).join('')).join('')}
<rect y="716" width="940" height="330" fill="var(--b)"/><rect y="716" width="940" height="10" fill="#fff" opacity=".45"/><path class="s" d="M0 1040V960L940 860V1040Z"/>${stand(second, sx, 800, 400)}${stand(main, mx, 880, 660)}${stand(third, tx2, 960, 230)}`, { fit: 'xMidYMax slice' });
}

export const folio: Layout = {
  css: () => `
h1,h2,h3{letter-spacing:-.015em}.btn{background:var(--accent);color:var(--on-accent);padding:0 28px;font-weight:600;transition:background .2s,color .2s}.btn:hover{background:var(--ink);color:var(--bg)}.btn2{border-bottom:1px solid;min-height:44px;font-weight:600;padding:0}.btn2:hover{color:var(--accent)}
header{display:grid;grid-template-columns:1fr auto;align-items:center;gap:24px;padding:22px var(--gut);border-bottom:1px solid var(--ink)}
.brand{font:400 27px/1.1 var(--disp);text-decoration:none}#nav{display:flex;gap:30px;font-size:15px;font-weight:500}#nav a{text-decoration:none;padding:10px 0;border-bottom:1px solid transparent}#nav a:hover{border-color:currentColor}
.hero{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.08fr)}.hero .t{padding:clamp(40px,6vw,96px) clamp(24px,4vw,72px) clamp(36px,4vw,64px) var(--gut);display:flex;flex-direction:column;justify-content:space-between;gap:48px;min-height:min(820px,86vh)}
.hero h1{font-size:clamp(46px,6.5vw,108px);line-height:.98}.hero .len-m{font-size:clamp(44px,5.9vw,96px)}.hero .len-l{font-size:clamp(40px,5.1vw,82px)}.hero .t p{font-size:20px;max-width:34ch}.hero .go{display:flex;flex-wrap:wrap;gap:12px 28px;margin-top:28px;align-items:center}.hero .art{position:relative;min-height:480px}.hero .art .pic{position:absolute;inset:0}
.place{color:var(--muted);font-weight:500;margin-bottom:22px}
section{padding-block:clamp(72px,9vw,150px)}h2{font-size:clamp(36px,4.6vw,72px);line-height:1.04}
#services .wrap{display:grid;grid-template-columns:4fr 7fr;gap:40px clamp(32px,6vw,110px)}#services .side p{color:var(--muted);margin-top:22px;max-width:26ch}#services .side div{position:sticky;top:48px}
#services li{display:grid;grid-template-columns:1fr 1fr;gap:8px 40px;padding:26px 0 28px;border-top:1px solid var(--ink);align-items:baseline;transition:padding .25s}#services li:last-child{border-bottom:1px solid var(--ink)}#services li:hover{padding-left:16px}#services h3{font-size:clamp(25px,2.4vw,36px);line-height:1.12}
#about{background:var(--field);color:var(--on-field);padding-block:0}#about .wrap{display:grid;grid-template-columns:5fr 7fr;gap:0 clamp(32px,6vw,110px);align-items:stretch}#about .art{margin-block:calc(-1*clamp(36px,5vw,72px)) 0;background:var(--accent);min-height:420px;overflow:hidden;position:relative}#about .art .pic{position:absolute;inset:0}#about .txt{padding-block:clamp(64px,8vw,130px)}#about .txt p{font-size:clamp(19px,1.55vw,23px);line-height:1.55;margin-top:30px;max-width:46ch}#about .txt p.story{font-size:17px}
#steps ol{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));margin-top:clamp(36px,4vw,64px)}#steps li{padding:4px 32px 8px;border-left:1px solid var(--ink)}#steps li>b{display:block;font:400 21px/1.3 var(--disp);color:var(--accent);margin-bottom:clamp(40px,6vw,92px)}#steps h3{font-size:30px;line-height:1.1;margin-bottom:12px}#steps li p{color:var(--muted)}
#booking{border-top:1px solid var(--ink)}#booking .wrap{display:grid;grid-template-columns:5fr 7fr;gap:40px clamp(32px,6vw,110px)}#booking .lead{font-size:20px;margin-top:22px;max-width:32ch;color:var(--muted)}
.fd label,.fd legend{font-weight:600;font-size:15px;margin-bottom:4px}.fd input,.fd select,.fd textarea{background-color:transparent;border:0;border-bottom:1px solid var(--ink);padding:8px 0;font-size:19px}.days label,.slots label{font-weight:400}.days span,.slots span{border:1px solid color-mix(in srgb,var(--ink) 30%,transparent)}.days input:checked+span,.slots input:checked+span{background:var(--ink);color:var(--bg);border-color:var(--ink)}.sent{background:var(--field);color:var(--on-field);padding:36px}.sent h3{font-size:30px;line-height:1.1}.note{color:var(--muted)}
footer{background:var(--accent);color:var(--on-accent);padding:clamp(64px,8vw,120px) 0 40px}footer h2{font-size:clamp(44px,7.4vw,124px);line-height:.98}footer .len-l{font-size:clamp(36px,5vw,84px)}footer dl{display:grid;grid-template-columns:repeat(3,1fr);gap:28px 48px;margin:clamp(40px,5vw,80px) 0 28px}footer dt{font-weight:600;border-top:1px solid;padding-top:14px;margin-bottom:6px}footer dd{font-size:19px;line-height:1.5}footer .acts{display:flex;flex-wrap:wrap;gap:8px 32px;margin-bottom:clamp(48px,6vw,96px)}footer .btn2:hover{color:inherit;border-width:2px}
@media(max-width:860px){header{padding-block:12px}.brand{font-size:23px}.hero,#services .wrap,#about .wrap,#booking .wrap{grid-template-columns:minmax(0,1fr)}.hero .t{min-height:0;padding:36px var(--gut) 40px;gap:30px}.hero .art{min-height:0;aspect-ratio:1/1.02}#services .side div{position:static}#services li{grid-template-columns:minmax(0,1fr);padding:20px 0}#about .art{aspect-ratio:1.2;min-height:0;margin-inline:calc(-1*var(--gut));margin-top:0}#steps ol{gap:0;grid-template-columns:minmax(0,1fr)}#steps li{border-left:0;border-top:1px solid var(--ink);padding:18px 0 28px;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,2fr);gap:0 20px}#steps li>b{margin:4px 0 0;grid-row:1/3}#steps h3{font-size:26px}footer dl{grid-template-columns:minmax(0,1fr)}}
:lang(zh) .hero h1{font-size:clamp(42px,5.4vw,88px);line-height:1.16}:lang(zh) h2{line-height:1.25;font-size:clamp(34px,3.9vw,60px)}:lang(zh) #services h2{font-size:clamp(34px,3.3vw,52px)}`,
  header: (x) => `<header><a class="brand" href="#main">${esc(x.c.brand)}</a>${menuButton(x)}<nav id="nav">${navLinks(x)}</nav></header>`,
  hero: (x) => `<div class="hero"><div class="t"><div>${placeOf(x.f) ? `<p class="place">${esc(placeOf(x.f))}</p>` : ''}<h1 class="${len(x.c.hero.title, 11, 17)}">${tx(x.c.hero.title)}</h1></div><div><p>${tx(x.c.hero.text)}</p><div class="go"><a class="btn" href="${goal(x)}">${tx(x.c.hero.cta)}</a><a class="btn2" href="${moreHref(x)}">${tx(x.c.hero.more)}</a></div></div></div><div class="art">${stillLife(x)}</div></div>`,
  sections: {
    services: (x) => `<section id="services"><div class="wrap"><div class="side"><div><h2>${tx(x.c.services.title)}</h2><p>${esc(x.s.suggested)}</p></div></div><ul>${x.c.services.items.map((i) => `<li><h3>${tx(i.name)}</h3><p>${tx(i.text)}</p></li>`).join('')}</ul></div></section>`,
    about: (x) => `<section id="about"><div class="wrap"><div class="art">${svg(600, 760, `<circle cx="300" cy="410" r="250" fill="var(--b)"/><path fill="#fff" opacity=".12" d="M0 0H600L0 640Z"/>${stand(x.art[1], 300, 640, 520)}`)}</div><div class="txt"><h2>${tx(x.c.about.title)}</h2><p>${tx(x.c.about.text)}</p><p class="story">${tx(x.c.about.story)}</p></div></div></section>`,
    steps: (x) => `<section id="steps"><div class="wrap"><h2>${tx(x.c.steps.title)}</h2><ol>${x.c.steps.items.map((i, n, all) => `<li><b>${esc(n === all.length - 1 ? x.s.seq[3] : x.s.seq[n]!)}</b><h3>${tx(i.name)}</h3><p>${tx(i.text)}</p></li>`).join('')}</ol></div></section>`,
    booking: (x) => `<section id="booking"><div class="wrap"><div><h2>${tx(x.c.booking.title)}</h2><p class="lead">${tx(x.c.booking.text)}</p></div>${demoForm(x)}</div></section>`
  },
  contact: (x) => `<footer id="contact"><div class="wrap"><h2 class="${len(x.c.brand, 9, 13)}">${esc(x.c.brand)}</h2><dl>${facts(x).map((f) => `<div><dt>${esc(f.label)}</dt><dd>${f.html}</dd></div>`).join('')}</dl><div class="acts">${actions(x)}</div>${colophon(x)}</div></footer>`
};
