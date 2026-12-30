import { BOT_TOKEN } from '../net/egress';

export interface Robots { allowed(path: string): boolean; crawlDelay: number }

/** Reads robots.txt the way RFC 9309 describes: our own group if there is one, otherwise *, longest match wins. */
export function parseRobots(text: string, token = BOT_TOKEN): Robots {
  const groups: { agents: string[]; rules: { allow: boolean; path: string }[]; delay: number }[] = [];
  let open = false;
  for (const raw of text.slice(0, 500_000).split(/\r\n|\r|\n/)) {
    const m = /^\s*([a-z-]+)\s*:\s*(.*?)\s*$/i.exec(raw.replace(/#.*/, ''));
    if (!m) continue;
    const [key, value] = [m[1]!.toLowerCase(), m[2]!];
    if (key === 'user-agent') {
      if (!open) groups.push({ agents: [], rules: [], delay: 0 });
      groups.at(-1)!.agents.push(value.toLowerCase());
      open = true;
    } else if (groups.length) {
      if (key === 'allow' || key === 'disallow') {
        open = false;
        if (value) groups.at(-1)!.rules.push({ allow: key === 'allow', path: value });
      } else if (key === 'crawl-delay') {
        open = false;
        groups.at(-1)!.delay = Number(value) || 0;
      }
    }
  }
  const mine = groups.filter((g) => g.agents.includes(token.toLowerCase()));
  const use = mine.length ? mine : groups.filter((g) => g.agents.includes('*'));
  const rules = use.flatMap((g) => g.rules).map((r) => ({ ...r, test: pattern(r.path) }));
  return {
    crawlDelay: Math.max(0, ...use.map((g) => g.delay)),
    allowed(path) {
      const hit = rules.filter((r) => r.test.test(path)).sort((a, b) => b.path.length - a.path.length || Number(b.allow) - Number(a.allow))[0];
      return hit?.allow ?? true;
    }
  };
}
// Runs of * are merged first: the pattern comes from the website, and "a*a*a*…" would otherwise be slow to match.
const pattern = (p: string) => {
  const end = p.endsWith('$');
  const body = (end ? p.slice(0, -1) : p).slice(0, 300).replace(/\*+/g, '*').split('*').slice(0, 6).map((s) => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*');
  return new RegExp(`^${body}${end ? '$' : ''}`);
};
export const ALLOW_ALL: Robots = { allowed: () => true, crawlDelay: 0 };
