import { lookup } from 'node:dns/promises';
import http from 'node:http';
import net, { type Socket } from 'node:net';
import tls from 'node:tls';
import ipaddr from 'ipaddr.js';
import { ProxyAgent, fetch as undiciFetch } from 'undici';

/**
 * The only way out to business websites. Addresses come from people, imports and web pages, so every connection is
 * checked here: public hosts only, web ports only, DNS resolved once and the checked address used, bytes and time capped.
 * The headless browser uses it as its proxy, so a page cannot reach our own network through a redirect or a sub-resource.
 */
export type FailCause =
  /** Refused by the rules in this file. */
  | 'blocked'
  /** Our own network or its proxy stopped it. Says nothing about the website. */
  | 'network'
  | 'dns' | 'refused' | 'timeout' | 'tls' | 'too_large' | 'redirects' | 'invalid';

export class NetError extends Error {
  constructor(public reason: FailCause, message: string) {
    super(message);
    this.name = 'NetError';
  }
}

const PRIVATE_NAMES = /(^|\.)(localhost|local|internal|intranet|lan|home|corp|private|localdomain|home\.arpa|onion)$/;

/** True only for addresses on the public internet. */
export function isPublicAddress(address: string): boolean {
  if (!ipaddr.isValid(address)) return false;
  const a = ipaddr.process(address); // turns ::ffff:10.0.0.1 into 10.0.0.1
  // Outside 2000::/3 nothing is globally routable, but the library still calls some of it unicast (::7f00:1).
  if (a.kind() === 'ipv6' && ((a as ipaddr.IPv6).parts[0]! & 0xe000) !== 0x2000) return false;
  return a.range() === 'unicast';
}

/** Normalises a host name and refuses anything that is not an ordinary public name. */
export function checkHost(raw: string): string {
  let host: string;
  try {
    // The URL parser turns 0x7f.1 and 2130706433 into dotted addresses, so disguised IPs are caught below.
    host = new URL(`http://${raw}`).hostname.toLowerCase().replace(/\.$/, '');
  } catch {
    throw new NetError('invalid', `"${raw.slice(0, 80)}" is not a valid host name.`);
  }
  if (host.startsWith('[') || net.isIP(host)) throw new NetError('blocked', 'Addresses given as an IP number are not opened.');
  if (!host.includes('.') || PRIVATE_NAMES.test(host)) throw new NetError('blocked', `${host} is not a public host name.`);
  return host;
}

export interface EgressOptions {
  /** Bytes per connection, both directions. Default 30 MB. */
  maxBytes?: number;
  /** Bytes over the life of this egress. Default 150 MB. */
  maxTotalBytes?: number;
  /** Longest life of one connection. Default 90 s. */
  maxMs?: number;
  connectMs?: number;
  maxConnections?: number;
  /** Tests only: serves these exact host names from a loopback port. No configuration or environment variable sets it. */
  fixtures?: Record<string, number>;
  /** Tests only: replaces DNS. */
  resolve?: (host: string) => Promise<string[]>;
  /** Upstream proxy. Defaults to HTTPS_PROXY; null forces direct connections. */
  upstream?: string | null;
}

export interface Egress {
  /** http://127.0.0.1:port, for Chromium's or undici's proxy setting. */
  url: string;
  /** Why the last connection to a host failed. Proxied clients only see "tunnel failed". */
  failure(host: string): NetError | undefined;
  /** Hosts refused by the rules above, for the analysis log and tests. */
  blocked(): string[];
  bytes(): number;
  close(): Promise<void>;
}

const explain = (host: string, e: unknown): NetError => {
  if (e instanceof NetError) return e;
  const code = (e as { code?: string })?.code ?? '';
  if (code === 'ENOTFOUND' || code === 'ENODATA') return new NetError('dns', `The domain name ${host} does not resolve.`);
  if (code === 'EAI_AGAIN' || code === 'ENETUNREACH' || code === 'ENETDOWN') return new NetError('network', 'This server has no working connection to look the address up.');
  if (code === 'ETIMEDOUT') return new NetError('timeout', `${host} did not answer in time.`);
  if (/CERT|TLS|SSL|ALTNAME|SELF_SIGNED|UNABLE_TO_VERIFY/i.test(code)) return new NetError('tls', `${host} has a security certificate problem.`);
  return new NetError('refused', `${host} refused or dropped the connection.`);
};

/** Resolves once and returns only checked addresses. One private address among several refuses the lot. */
async function resolvePublic(host: string, resolve?: EgressOptions['resolve']): Promise<string[]> {
  const found = resolve ? await resolve(host) : (await lookup(host, { all: true })).map((a) => a.address);
  if (!found.length) throw new NetError('dns', `The domain name ${host} does not resolve.`);
  if (!found.every(isPublicAddress)) throw new NetError('blocked', `${host} points to a private network address.`);
  return found.sort((a, b) => net.isIP(a) - net.isIP(b)).slice(0, 3);
}

function connectSocket(target: net.TcpNetConnectOpts, host: string, ms: number, secure = false): Promise<Socket> {
  return new Promise((ok, fail) => {
    const s: Socket = secure ? tls.connect({ ...target, servername: target.host } as tls.ConnectionOptions) : net.connect(target);
    const t = setTimeout(() => s.destroy(new NetError('timeout', `${host} did not answer in time.`)), ms);
    s.once(secure ? 'secureConnect' : 'connect', () => (clearTimeout(t), s.off('error', fail), ok(s)));
    s.once('error', (e) => (clearTimeout(t), fail(e)));
  });
}

/** Opens a tunnel through the installation's own proxy, which then does the DNS lookup and the final connection. */
async function viaUpstream(upstream: URL, host: string, port: number, ms: number): Promise<Socket> {
  const secure = upstream.protocol === 'https:';
  const s = await connectSocket({ host: upstream.hostname, port: Number(upstream.port) || (secure ? 443 : 80) }, host, ms, secure).catch(() => {
    throw new NetError('network', 'The network proxy of this server could not be reached.');
  });
  const auth = upstream.username ? `Proxy-Authorization: Basic ${Buffer.from(`${decodeURIComponent(upstream.username)}:${decodeURIComponent(upstream.password)}`).toString('base64')}\r\n` : '';
  s.write(`CONNECT ${host}:${port} HTTP/1.1\r\nHost: ${host}:${port}\r\n${auth}\r\n`);
  const head = await new Promise<string>((ok, fail) => {
    let buf = Buffer.alloc(0);
    const t = setTimeout(() => done(new NetError('timeout', `${host} did not answer in time.`)), ms);
    const done = (e: Error | null, text = '') => {
      clearTimeout(t);
      s.off('data', data).off('error', error).off('close', closed);
      if (e) {
        s.on('error', () => {});
        s.destroy();
        fail(e);
      } else ok(text);
    };
    const data = (d: Buffer) => {
      buf = Buffer.concat([buf, d]);
      const end = buf.indexOf('\r\n\r\n');
      if (end < 0) return buf.length > 16_384 ? done(new NetError('network', 'The network proxy of this server sent an invalid answer.')) : undefined;
      s.pause();
      if (buf.length > end + 4) s.unshift(buf.subarray(end + 4));
      done(null, buf.subarray(0, end).toString('latin1'));
    };
    const error = () => done(new NetError('network', 'The network proxy of this server dropped the connection.'));
    const closed = error;
    s.on('data', data).on('error', error).on('close', closed);
  });
  const status = Number(/^HTTP\/1\.[01] (\d{3})/.exec(head)?.[1]);
  if (status === 200) return s;
  s.on('error', () => {});
  s.destroy();
  if (status === 504) throw new NetError('timeout', `${host} did not answer in time.`);
  // A gateway error means the proxy tried and failed. If the name does not resolve here either, that is the reason.
  if (status === 502) {
    const gone = await lookup(host).then(() => false, (e) => e.code === 'ENOTFOUND');
    throw gone ? new NetError('dns', `The domain name ${host} does not resolve.`) : new NetError('refused', `${host} refused or dropped the connection.`);
  }
  throw new NetError('network', `The network this server runs on does not allow connections to ${host} (proxy answered ${status || 'nothing usable'}).`);
}

export async function startEgress(o: EgressOptions = {}): Promise<Egress> {
  const { maxBytes = 30e6, maxTotalBytes = 150e6, maxMs = 90_000, connectMs = 15_000, maxConnections = 256 } = o;
  const env = process.env.HTTPS_PROXY || process.env.https_proxy;
  const upstream = o.upstream === null ? null : (o.upstream ?? env) ? new URL((o.upstream ?? env)!) : null;
  const failures = new Map<string, NetError>();
  const blocked = new Set<string>();
  const open = new Set<Socket>();
  let total = 0;

  /** Every rule is applied here, for CONNECT and plain HTTP alike. */
  async function dial(rawHost: string, port: number): Promise<{ socket: Socket; host: string }> {
    let host = rawHost;
    try {
      host = checkHost(rawHost);
      if (port !== 80 && port !== 443) throw new NetError('blocked', `Port ${port} is not a web port.`);
      if (total > maxTotalBytes) throw new NetError('too_large', 'The page downloaded too much data.');
      const fixture = o.fixtures?.[host];
      let socket: Socket;
      if (fixture !== undefined) socket = await connectSocket({ host: '127.0.0.1', port: fixture }, host, connectMs);
      else if (upstream) {
        // The proxy resolves the name itself. Where our own DNS works too, private answers are still refused.
        await resolvePublic(host, o.resolve).catch((e) => {
          if (e instanceof NetError && e.reason === 'blocked') throw e;
        });
        socket = await viaUpstream(upstream, host, port, connectMs);
      } else {
        const addresses = await resolvePublic(host, o.resolve);
        let last: unknown;
        let s: Socket | undefined;
        for (const address of addresses) {
          s = await connectSocket({ host: address, port }, host, connectMs).catch((e) => ((last = e), undefined));
          if (s) break;
        }
        if (!s) throw last;
        socket = s;
      }
      failures.delete(host);
      return { socket, host };
    } catch (e) {
      const err = explain(host, e);
      failures.set(host, err);
      if (err.reason === 'blocked' || err.reason === 'invalid') blocked.add(`${host}:${port}`);
      throw err;
    }
  }

  /** An open tunnel that ends without one byte back: behind a proxy nobody can tell whether the site or the proxy hung up. */
  const silent = (host: string) =>
    upstream && o.fixtures?.[host] === undefined
      ? new NetError('network', `The connection to ${host} ended without an answer, behind the network proxy this server uses.`)
      : new NetError('refused', `${host} dropped the connection.`);

  /** Counts and limits what passes through, and ties the two ends together. */
  function meter(remote: Socket, host: string, client?: Socket) {
    let used = 0;
    const stop = (e: NetError) => (failures.set(host, e), remote.destroy(), client?.destroy());
    const count = (d: Buffer) => {
      used += d.length;
      total += d.length;
      if (used > maxBytes || total > maxTotalBytes) stop(new NetError('too_large', `${host} sent more data than allowed.`));
    };
    const t = setTimeout(() => stop(new NetError('timeout', `The connection to ${host} was open for too long.`)), maxMs);
    open.add(remote);
    remote.on('data', count).on('error', () => client?.destroy()).on('close', () => {
      clearTimeout(t);
      open.delete(remote);
      if (client && !used && !client.destroyed && !failures.has(host)) failures.set(host, silent(host));
      client?.destroy();
    });
    client?.on('data', (d: Buffer) => void (total += d.length)).on('error', () => remote.destroy()).on('close', () => remote.destroy());
  }

  const refuse = (e: unknown) => (e instanceof NetError && (e.reason === 'blocked' || e.reason === 'invalid') ? 403 : 502);

  const server = http.createServer(async (req, res) => {
    // Plain HTTP arrives as "GET http://host/path". Anything else is somebody poking at the proxy itself.
    let u: URL;
    try {
      u = new URL(req.url ?? '');
      if (u.protocol !== 'http:') throw new Error();
    } catch {
      return void res.writeHead(400).end();
    }
    try {
      const { socket, host } = await dial(u.hostname, Number(u.port) || 80);
      meter(socket, host);
      const headers: http.OutgoingHttpHeaders = { ...req.headers, host: u.host, connection: 'close' };
      for (const h of ['proxy-connection', 'proxy-authorization', 'keep-alive', 'te', 'trailer', 'upgrade']) delete headers[h];
      const out = http.request({ createConnection: () => socket, method: req.method, path: u.pathname + u.search, headers, setHost: false }, (r) => {
        const back = { ...r.headers };
        for (const h of ['connection', 'keep-alive', 'proxy-authenticate', 'upgrade']) delete back[h];
        res.writeHead(r.statusCode ?? 502, back);
        r.pipe(res).on('error', () => socket.destroy());
        r.on('aborted', () => res.destroy());
      });
      out.on('error', () => {
        if (!failures.has(host)) failures.set(host, silent(host));
        if (res.headersSent) res.destroy();
        else res.writeHead(502, { 'x-scout-egress': 'error' }).end();
      });
      res.on('close', () => socket.destroy());
      req.pipe(out);
    } catch (e) {
      res.writeHead(refuse(e), { 'x-scout-egress': (e as NetError).reason ?? 'error' }).end();
    }
  });
  server.on('connect', async (req, client: Socket, head: Buffer) => {
    client.on('error', () => client.destroy());
    const m = /^(\[[^\]]+\]|[^:]+):(\d{1,5})$/.exec(req.url ?? '');
    try {
      if (!m) throw new NetError('invalid', 'Bad CONNECT target.');
      const { socket, host } = await dial(m[1]!, Number(m[2]));
      if (client.destroyed) return void socket.destroy();
      meter(socket, host, client);
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (head.length) socket.write(head);
      client.pipe(socket).pipe(client);
    } catch (e) {
      client.end(`HTTP/1.1 ${refuse(e)} Refused\r\nX-Scout-Egress: ${(e as NetError).reason ?? 'error'}\r\nContent-Length: 0\r\n\r\n`);
    }
  });
  server.on('upgrade', (_req, s) => s.destroy());
  server.on('clientError', (_e, s) => s.destroy());
  server.maxConnections = maxConnections;
  await new Promise<void>((ok, fail) => server.once('error', fail).listen(0, '127.0.0.1', ok));
  server.unref();

  return {
    url: `http://127.0.0.1:${(server.address() as net.AddressInfo).port}`,
    failure: (h) => failures.get(h.toLowerCase().replace(/\.$/, '')),
    blocked: () => [...blocked],
    bytes: () => total,
    close: () =>
      new Promise((ok) => {
        for (const s of open) s.destroy();
        server.close(() => ok());
        server.closeAllConnections();
      })
  };
}

/* ---------- fetch ---------- */

export interface SafeFetchOptions {
  method?: 'GET' | 'HEAD';
  headers?: Record<string, string>;
  /** Body limit. Larger answers fail with too_large. Default 2 MB. */
  maxBytes?: number;
  timeoutMs?: number;
  maxRedirects?: number;
  egress?: Egress;
}
export interface SafeResponse {
  url: string;
  status: number;
  headers: Headers;
  body: Buffer;
  text(): string;
  redirects: string[];
}

export const BOT_TOKEN = 'KodeScout';
export const userAgent = (chrome = '153') => `Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${chrome}.0.0.0 Safari/537.36 ${BOT_TOKEN}/1.0`;

let shared: Promise<Egress> | undefined;
/** One long-lived egress for small requests. Its total is unlimited because it serves the whole process. */
const sharedEgress = () => (shared ??= startEgress({ maxBytes: 10e6, maxTotalBytes: Infinity, maxMs: 60_000 }));

/** Fetches a public URL through the guard. Redirects are followed by hand so every hop is checked. */
export async function safeFetch(url: string, o: SafeFetchOptions = {}): Promise<SafeResponse> {
  const { method = 'GET', maxBytes = 2e6, timeoutMs = 15_000, maxRedirects = 5 } = o;
  const egress = o.egress ?? (await sharedEgress());
  const signal = AbortSignal.timeout(timeoutMs);
  const agent = new ProxyAgent({ uri: egress.url, proxyTunnel: true, connect: { timeout: timeoutMs } });
  const redirects: string[] = [];
  let current = url;
  let host = '';
  try {
    for (;;) {
      let u: URL;
      try {
        u = new URL(current);
      } catch {
        throw new NetError('invalid', 'That is not a valid web address.');
      }
      if (u.protocol !== 'http:' && u.protocol !== 'https:') throw new NetError('blocked', `Only web addresses are opened, not ${u.protocol}`);
      if (u.username || u.password) throw new NetError('blocked', 'Addresses with a user name or password are not opened.');
      host = checkHost(u.hostname);
      const res = await undiciFetch(u, { method, redirect: 'manual', dispatcher: agent, signal, headers: { 'user-agent': userAgent(), accept: 'text/html,application/xhtml+xml,*/*;q=0.8', 'accept-language': 'en-MY,en;q=0.9,ms;q=0.8,zh;q=0.7', ...o.headers } });
      const next = res.status >= 300 && res.status < 400 ? res.headers.get('location') : null;
      if (next) {
        await res.body?.cancel();
        if (redirects.length >= maxRedirects) throw new NetError('redirects', `${host} redirects more than ${maxRedirects} times.`);
        current = new URL(next, u).toString();
        redirects.push(current);
        continue;
      }
      const chunks: Uint8Array[] = [];
      let size = 0;
      for await (const c of res.body ?? []) {
        size += c.length;
        if (size > maxBytes) throw new NetError('too_large', `${host} sent more than ${Math.round(maxBytes / 1000)} KB.`);
        chunks.push(c);
      }
      const body = Buffer.concat(chunks);
      return { url: u.toString(), status: res.status, headers: res.headers as unknown as Headers, body, redirects, text: () => decode(body, res.headers.get('content-type')) };
    }
  } catch (e) {
    if (e instanceof NetError) throw e;
    if (signal.aborted) throw new NetError('timeout', `${host} did not answer within ${Math.round(timeoutMs / 1000)} seconds.`);
    // The tunnel's own reason is more precise than the client's "fetch failed".
    const deep = (x: unknown): unknown => ((x as Error)?.cause ? deep((x as Error).cause) : x);
    throw egress.failure(host) ?? explain(host, deep(e));
  } finally {
    void agent.destroy().catch(() => {});
  }
}

function decode(b: Buffer, type: string | null) {
  const label = /charset=["']?([\w-]+)/i.exec(type ?? '')?.[1] ?? /<meta[^>]+charset=["']?([\w-]+)/i.exec(b.subarray(0, 2048).toString('latin1'))?.[1] ?? 'utf-8';
  try {
    return new TextDecoder(label).decode(b);
  } catch {
    return b.toString('utf8');
  }
}
