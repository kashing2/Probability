import type { Lang, Mode } from '../schema';
import { EN } from './en';
import { MS } from './ms';
import type { Pack } from './types';
import { ZH } from './zh';

const PACKS: Record<Lang, Record<string, Pack>> = { en: EN, zh: ZH, ms: MS };
/** What visitors to each kind of business usually come to do. */
const MODE: Record<Mode, string[]> = {
  appointment: ['dental', 'clinic', 'veterinary', 'beauty', 'spa', 'automotive', 'homeservices'],
  table: ['restaurant', 'entertainment'],
  quote: ['catering', 'renovation', 'interior', 'printing', 'manufacturing', 'logistics', 'events'],
  order: ['cafe', 'grocery', 'pharmacy', 'gifts', 'hardware', 'electronics', 'fashion'],
  stay: ['hotel'],
  visit: ['fitness', 'education', 'childcare', 'cardealer', 'realestate', 'furniture'],
  enquiry: ['travel', 'legal', 'finance', 'professional']
};
const known = (industry: string | null | undefined) => (industry && EN[industry] ? industry : 'professional');
export const packFor = (industry: string | null | undefined, lang: Lang): Pack => PACKS[lang][known(industry)]!;
export const modeFor = (industry: string | null | undefined): Mode => (Object.keys(MODE) as Mode[]).find((m) => MODE[m].includes(known(industry))) ?? 'enquiry';
