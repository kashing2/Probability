import http from 'node:http';
import type { AddressInfo } from 'node:net';

/** Local websites for the analyser. Reached through made-up host names that only the test's egress knows. */
const year = new Date().getFullYear();
const para = '<p>We are a family clinic for you and your children, and our team will explain the price before we start with any treatment. The clinic is open from Monday to Saturday and you are welcome to ask for help.</p>';

const good = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Klinik Pergigian Sinar | Dentist in Ipoh</title><meta name="description" content="Family dental clinic in Ipoh. See treatments and prices, meet the dentists and book an appointment online.">
<meta property="og:title" content="Klinik Pergigian Sinar"><meta property="og:description" content="Dentist in Ipoh"><meta property="og:image" content="/a.png"><link rel="icon" href="data:,">
<script type="application/ld+json">{"@context":"https://schema.org","@type":"Dentist","name":"Klinik Pergigian Sinar"}</script>
<style>body{margin:0;font:17px/1.6 sans-serif;color:#111;background:#fff}header,main,footer{padding:20px}nav a,.b{display:inline-block;padding:12px;color:#06345c}.b{background:#06345c;color:#fff}img{width:200px;height:120px}input,textarea,button{font-size:16px;min-height:44px;display:block}</style></head>
<body><header><nav aria-label="Main"><a href="/">Home</a><a href="/treatments">Treatments</a><a href="/team">Team</a><a href="/contact">Contact</a><a href="/ms" lang="ms">BM</a></nav></header>
<main><h1>Gentle dental care in Ipoh</h1><a class="b" href="/appointment">Book an appointment</a><a class="b" href="https://wa.me/60123456789">WhatsApp us</a>${para.repeat(3)}
<img src="/a.png" alt="The clinic entrance"><form action="/enquire" method="post"><label>Name <input name="name"></label><label>Phone <input name="phone"></label><label>Message <textarea name="m"></textarea></label><button>Send enquiry</button></form></main>
<footer><p><a class="b" href="tel:+6052551234">05-255 1234</a> <a class="b" href="mailto:hello@sinar.example.my">hello@sinar.example.my</a></p><p>© ${year} Klinik Pergigian Sinar</p></footer></body></html>`;

const old = `<html><head><title>Home</title><meta name="GENERATOR" content="Microsoft FrontPage 4.0"><script src="/jquery.js"></script></head><body bgcolor="#ffffff">
<center><marquee>Welcome to our website</marquee></center><table width="1100"><tr><td width="200"><table><tr><td><a href="/gone1"><font size="1" color="#cccccc">Products</font></a></td></tr></table><table><tr><td><a href="/gone2"><font size="1" color="#cccccc">Gallery</font></a></td></tr></table></td>
<td width="900"><font size="1">We sell and repair air conditioners for homes and offices in Ipoh. Tel: 05-254 1111. ${'Good price and good service for you. '.repeat(20)}</font><img src="/a.png"><img src="/a.png"></td></tr></table><center><font size="1">Copyright 2011 Aircond Lama Enterprise</font></center></body></html>`;

const challenge = '<!doctype html><title>Just a moment...</title><body><h1>Checking your browser before accessing the site</h1><script src="/cdn-cgi/challenge-platform/h/b/orchestrate.js"></script></body>';
const parked = '<!doctype html><title>kedai.test</title><body><h1>kedai.test</h1><p>This domain is for sale. Buy this domain today.</p></body>';
/** Tries to use the visitor to reach our own network in every way a page can. */
const hostile = (port: number) => `<!doctype html><html lang="en"><head><meta name="viewport" content="width=device-width"><title>Kedai Jahat website</title></head><body><h1>Kedai</h1>${para}<nav><a href="/a">Alpha</a><a href="/b">Beta</a><a href="/c">Gamma</a></nav><p id="r"></p>
<img src="http://127.0.0.1:${port}/secret.png"><img src="http://localhost:${port}/secret.png"><iframe src="http://169.254.169.254/latest/meta-data/"></iframe><iframe src="http://[::1]:${port}/secret"></iframe>
<script>alert('stop'); window.open('http://127.0.0.1:${port}/secret-popup'); fetch('http://127.0.0.1:${port}/secret-fetch').then(r=>r.text()).then(t=>document.getElementById('r').textContent='LEAK '+t).catch(()=>{});
fetch('/bounce').catch(()=>{}); try{new WebSocket('ws://127.0.0.1:${port}/secret-ws')}catch(e){}; navigator.serviceWorker?.register('/sw.js').catch(()=>{});</script></body></html>`;

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64');

export async function startSites() {
  /** Every request that arrived, as "host path". */
  const hits: string[] = [];
  const agents = new Set<string>();
  let port = 0;
  const server = http.createServer((req, res) => {
    const host = (req.headers.host ?? '').split(':')[0]!;
    const path = req.url!.split('?')[0]!;
    hits.push(`${host} ${path}`);
    agents.add(req.headers['user-agent'] ?? '');
    const send = (code: number, body: string | Buffer, type = 'text/html; charset=utf-8', h = {}) => res.writeHead(code, { 'content-type': type, ...h }).end(body);
    if (path.endsWith('.png')) return send(200, PNG, 'image/png');
    if (path === '/robots.txt') return host === 'norobots.test' ? send(200, 'User-agent: *\nDisallow: /', 'text/plain') : send(404, '');
    switch (host) {
      case 'good.test': return send(200, good);
      case 'old.test': return path === '/' ? send(200, old) : path === '/jquery.js' ? send(200, 'window.jQuery={fn:{jquery:"1.4.2"}}', 'text/javascript') : send(404, 'no');
      case 'challenge.test': return send(path === '/' ? 403 : 200, challenge);
      case 'parked.test': return send(200, parked);
      case 'broken.test': return send(503, 'Service unavailable');
      case 'norobots.test': return send(200, good);
      case 'hostile.test': return path === '/bounce' ? send(302, '', 'text/html', { location: 'http://169.254.169.254/latest/meta-data/' }) : send(200, hostile(port));
      case 'redirect.test': return send(302, '', 'text/html', { location: 'http://169.254.169.254/latest/meta-data/' });
      // Anything else means the guard let a private address through.
      default: return send(200, 'SECRET');
    }
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  port = (server.address() as AddressInfo).port;
  const names = ['good', 'old', 'challenge', 'parked', 'broken', 'norobots', 'hostile', 'redirect'];
  return { port, hits, agents, fixtures: Object.fromEntries(names.map((n) => [`${n}.test`, port])), close: () => new Promise((r) => (server.closeAllConnections(), server.close(r))) };
}
