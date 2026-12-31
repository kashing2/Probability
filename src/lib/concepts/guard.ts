import type { ConceptContent } from './schema';

/** Every sentence a visitor would read, with a path for messages. */
export function texts(c: ConceptContent): { path: string; text: string }[] {
  const out: { path: string; text: string }[] = [];
  const walk = (v: unknown, path: string) => {
    if (typeof v === 'string') out.push({ path, text: v });
    else if (v && typeof v === 'object') for (const [k, x] of Object.entries(v)) walk(x, path ? `${path}.${k}` : k);
  };
  const { hero, services, about, steps, booking, contact } = c;
  walk({ hero, services, about, steps, booking, contact }, '');
  return out;
}

/** Wording that would be a claim about the business: ranking, reviews, awards, history, credentials, prices, guarantees. */
const CLAIMS: [RegExp, string][] = [
  [/\d|[０-９]/, 'a number'],
  [/\b(RM|MYR|USD)\b|令吉|\bringgit\b/i, 'a price'],
  [/\b(award|awards|award[- ]winning|winner|voted|top[- ]rated|best|leading|premier|number one|world[- ]class|unrivalled|most trusted)\b/i, 'a ranking or award'],
  [/获奖|得奖|最好的|第一名|领先|首选|顶级|口碑/, 'a ranking or award'],
  [/\b(anugerah|terbaik|terunggul|nombor satu|pilihan utama|paling dipercayai)\b/i, 'a ranking or award'],
  [/\b(testimonials?|reviews?|rated|stars?|happy (customers|clients|patients)|satisfied (customers|clients))\b|好评|五星|评价|\b(ulasan|testimoni|bintang)\b/i, 'reviews'],
  [/\b(years? of (experience|service)|since \w+|established|decades?|family[- ](run|owned)|generations?|founded)\b|多年经验|创立于|创办于|百年|世代|\b(sejak|berpengalaman|turun[- ]temurun|ditubuhkan)\b/i, 'the history of the business'],
  [/\b(certified|licensed|accredited|qualified|ISO|halal|registered|insured|MOH|KKM|LHDN)\b|认证|持牌|执照|清真|\b(bertauliah|berlesen|diiktiraf|berdaftar)\b/i, 'a credential'],
  [/\b(guarantee[ds]?|guaranteed|cheapest|lowest price|free of charge|for free|free (consultation|delivery|quote|quotation|trial|gift|check[- ]?up|estimate|parking)|discount|promotion|pain[- ]?less|100%)\b|保证|最便宜|免费|优惠|折扣|无痛|\b(dijamin|jaminan|percuma|diskaun|termurah|tanpa sakit)\b/i, 'a promise or offer'],
  [/\b(Dr\.?|Doctor|Mr\.?|Ms\.?|Mrs\.?|Dato'?|Datuk|Encik|Puan) [A-Z]/, 'a named person']
];
export interface ClaimHit { path: string; text: string; what: string }
/** Lists claims the business record cannot support. Placeholders in [[brackets]] are exempt, because they ask instead of claiming. */
export const findClaims = (c: ConceptContent): ClaimHit[] =>
  texts(c).flatMap(({ path, text }) => {
    const t = text.replace(/\[\[[\s\S]*?\]\]/g, '');
    const hit = CLAIMS.find(([r]) => r.test(t));
    return hit ? [{ path, text, what: hit[1] }] : [];
  });

/** Capitalised words inside a sentence that the record does not contain. Catches people, places and brands a model made up. Latin text only. */
export function unknownNames(text: string, known: string[]): string[] {
  const have = new Set(known.join(' ').toLowerCase().split(/[^\p{L}]+/u));
  return [...text.matchAll(/(?<=[\p{Ll},;:] )\p{Lu}[\p{L}'’]+/gu)].map((m) => m[0]).filter((w) => !have.has(w.toLowerCase()) && !/^(I|WhatsApp|Malaysia|Malaysian)$/.test(w));
}
