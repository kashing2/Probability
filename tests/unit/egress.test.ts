import http from 'node:http';
import net from 'node:net';
import { afterEach, describe, expect, it } from 'vitest';
import { checkHost, isPublicAddress, safeFetch, startEgress, type Egress, type EgressOptions } from '@/server/net/egress';

const open: { close(): unknown }[] = [];
afterEach(async () => {
  for (const x of open.splice(0)) await x.close();
});
const egress = async (o: EgressOptions): Promise<Egress> => {
  const e = await startEgress({ upstream: null, ...o });
  open.push(e);
  return e;
};
const serve = async (fn: http.RequestListener) => {
  const s = http.createServer(fn).listen(0, '127.0.0.1');
  await new Promise((r) => s.once('listening', r));
  open.push({ close: () => (s.closeAllConnections(), s.close()) });
  return (s.address() as net.AddressInfo).port;
};
const reason = (p: Promise<unknown>) => p.then(() => 'ok', (e) => e.reason ?? String(e));

describe('address rules', () => {
  it('accepts only public addresses', () => {
    for (const a of ['8.8.8.8', '2606:4700::1111', '::ffff:8.8.8.8']) expect(isPublicAddress(a), a).toBe(true);
    for (const a of ['10.0.0.1', '172.16.0.1', '192.168.1.1', '127.0.0.1', '169.254.169.254', '100.64.0.1', '0.0.0.0', '224.0.0.1', '240.0.0.1', '255.255.255.255', '198.18.0.1', '192.0.0.1',
      '::1', '::', 'fe80::1', 'fc00::1', 'fd12::1', 'ff02::1', '::ffff:127.0.0.1', '::ffff:a9fe:a9fe', '::7f00:1', '64:ff9b::7f00:1', '2002:7f00:1::', '2001:db8::1', 'not-an-ip'])
      expect(isPublicAddress(a), a).toBe(false);
  });
  it('refuses IP numbers in any notation and names that are not public', () => {
    for (const h of ['127.0.0.1', '2130706433', '0x7f.1', '017700000001', '[::1]', '[::ffff:10.0.0.1]', 'localhost', 'LOCALHOST.', 'foo.localhost', 'db', 'printer.local', 'metadata.google.internal', 'a b.com', ''])
      expect(() => checkHost(h), h).toThrow();
    expect(checkHost('Klinik.COM.my.')).toBe('klinik.com.my');
  });
});

describe('egress', () => {
  it('refuses names that resolve to a private address, even when only one of several is private', async () => {
    const e = await egress({ resolve: async () => ['8.8.8.8', '10.0.0.5'] });
    expect(await reason(safeFetch('http://shop.example.com/', { egress: e }))).toBe('blocked');
    expect(e.blocked()).toEqual(['shop.example.com:80']);
  });
  it('looks a name up once per connection, so a second answer cannot swap the address', async () => {
    let calls = 0;
    const e = await egress({ connectMs: 150, resolve: async () => (calls++ ? ['127.0.0.1'] : ['203.0.114.1']) });
    await reason(safeFetch('http://rebind.example.com/', { egress: e, timeoutMs: 1000 }));
    expect(calls).toBe(1);
  });
  it('allows web ports only', async () => {
    const e = await egress({ resolve: async () => ['8.8.8.8'] });
    expect(await reason(safeFetch('http://a.example.com:8080/', { egress: e }))).toBe('blocked');
  });
  it('checks every redirect and stops after five', async () => {
    const port = await serve((q, r) => r.writeHead(302, { location: q.url === '/meta' ? 'http://169.254.169.254/latest' : q.url === '/file' ? 'file:///etc/passwd' : '/loop' }).end());
    const e = await egress({ fixtures: { 'site.test': port } });
    expect(await reason(safeFetch('http://site.test/meta', { egress: e }))).toBe('blocked');
    expect(await reason(safeFetch('http://site.test/file', { egress: e }))).toBe('blocked');
    expect(await reason(safeFetch('http://site.test/loop', { egress: e }))).toBe('redirects');
  });
  it('caps the size of an answer and of a connection', async () => {
    const port = await serve((_q, r) => r.end(Buffer.alloc(400_000)));
    const e = await egress({ fixtures: { 'big.test': port }, maxBytes: 200_000 });
    expect(await reason(safeFetch('http://big.test/', { egress: e, maxBytes: 50_000 }))).toBe('too_large');
    expect(await reason(safeFetch('http://big.test/', { egress: e, maxBytes: 9e6 }))).toBe('too_large');
  });
  it('tells timeouts, refusals and missing names apart', async () => {
    const slow = await serve(() => {});
    const gone = net.createServer().listen(0, '127.0.0.1');
    await new Promise((r) => gone.once('listening', r));
    const dead = (gone.address() as net.AddressInfo).port;
    await new Promise((r) => gone.close(r));
    const e = await egress({ fixtures: { 'slow.test': slow, 'dead.test': dead }, resolve: async () => { throw Object.assign(new Error(), { code: 'ENOTFOUND' }); } });
    expect(await reason(safeFetch('http://slow.test/', { egress: e, timeoutMs: 300 }))).toBe('timeout');
    expect(await reason(safeFetch('http://dead.test/', { egress: e }))).toBe('refused');
    expect(await reason(safeFetch('http://nobody.example.com/', { egress: e }))).toBe('dns');
  });
  it('answers a request aimed at the proxy itself with an error', async () => {
    const e = await egress({});
    expect((await fetch(e.url)).status).toBe(400);
  });
});

describe('behind a network proxy', () => {
  const proxy = async (answer: string, seen: string[] = []) => {
    const s = http.createServer();
    s.on('connect', (q, c) => (seen.push(q.url!), c.on('error', () => {}), c.end(answer)));
    s.listen(0, '127.0.0.1');
    await new Promise((r) => s.once('listening', r));
    open.push({ close: () => (s.closeAllConnections(), s.close()) });
    return `http://127.0.0.1:${(s.address() as net.AddressInfo).port}`;
  };
  it('blames our network, not the website, when the proxy refuses', async () => {
    const e = await egress({ upstream: await proxy('HTTP/1.1 403 Forbidden\r\n\r\n'), resolve: async () => ['8.8.8.8'] });
    expect(await reason(safeFetch('https://klinik.example.com/', { egress: e }))).toBe('network');
  });
  it('does not call a website down when a proxy opens the tunnel and hangs up', async () => {
    const e = await egress({ upstream: await proxy('HTTP/1.1 200 OK\r\n\r\n'), resolve: async () => ['8.8.8.8'] });
    expect(await reason(safeFetch('http://klinik.example.com/', { egress: e }))).toBe('network');
    expect(await reason(safeFetch('https://klinik.example.com/', { egress: e }))).toBe('network');
  });
  it('still refuses private targets before asking the proxy', async () => {
    const seen: string[] = [];
    const e = await egress({ upstream: await proxy('HTTP/1.1 200 OK\r\n\r\n', seen), resolve: async () => ['192.168.0.10'] });
    expect(await reason(safeFetch('https://intranet.example.com/', { egress: e }))).toBe('blocked');
    expect(await reason(safeFetch('http://127.0.0.1/', { egress: e }))).toBe('blocked');
    expect(seen).toEqual([]);
  });
});
