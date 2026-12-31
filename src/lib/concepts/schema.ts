import { z } from 'zod';

export const LANGS = ['en', 'zh', 'ms'] as const;
export type Lang = (typeof LANGS)[number];
export const LANG_LABEL: Record<Lang, string> = { en: 'English', zh: '简体中文', ms: 'Bahasa Melayu' };
export const DIRECTION_IDS = ['folio', 'billboard', 'clear', 'nocturne', 'kakilima', 'workshop'] as const;
export type DirectionId = (typeof DIRECTION_IDS)[number];

/** What a visitor does on the site. Decides the form, the button words and the steps. */
export const MODES = ['appointment', 'table', 'quote', 'order', 'stay', 'visit', 'enquiry'] as const;
export type Mode = (typeof MODES)[number];
/** Sections that can be reordered or hidden. The hero always opens the page and contact always closes it. */
export const SECTIONS = ['services', 'about', 'steps', 'booking'] as const;
export type SectionId = (typeof SECTIONS)[number];

const line = (n: number) => z.string().trim().min(1, 'This cannot be empty.').max(n, `Keep this under ${n} characters.`);
/**
 * Everything in a concept that a person may edit. Facts about the business (name, address, phone, hours) are not here:
 * they are read from the business record each time a page is rendered, so a concept cannot drift away from the record.
 * Text inside [[double brackets]] is shown as a marked placeholder for the owner to confirm.
 */
export const conceptContent = z.object({
  v: z.literal(1),
  /** Short form of the business name for the masthead. The full name still appears in the label and the footer. */
  brand: line(60),
  /** Industry id, used for artwork. */
  art: z.string().max(40),
  /** Palette id within the direction. An unknown id falls back to the direction's first palette. */
  palette: z.string().max(40),
  mode: z.enum(MODES),
  order: z.array(z.enum(SECTIONS)).max(4).transform((a) => [...new Set(a)]),
  hero: z.object({ title: line(90), text: line(280), cta: line(32), more: line(32) }),
  services: z.object({ title: line(70), items: z.array(z.object({ name: line(60), text: line(180) })).min(1).max(8) }),
  about: z.object({ title: line(90), text: line(600), story: line(300) }),
  steps: z.object({ title: line(70), items: z.array(z.object({ name: line(50), text: line(180) })).min(2).max(4) }),
  booking: z.object({ title: line(70), text: line(280), button: line(32) }),
  contact: z.object({ title: line(70) })
});
export type ConceptContent = z.output<typeof conceptContent>;

/** The only facts a concept may state, straight from the business record. */
export interface ConceptFacts {
  id: string;
  name: string;
  city: string | null;
  state: string | null;
  address: string | null;
  phone: string | null;
  email: string | null;
  hours: string | null;
  whatsapp: string | null;
  industry: string | null;
  isSample: boolean;
}
