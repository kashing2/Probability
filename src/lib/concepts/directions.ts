import type { DirectionId } from './schema';

/** Colours of one palette. Text pairs (ink/bg, muted/bg, onField/field, onAccent/accent) are checked for AA contrast in tests. */
export interface Palette {
  id: string;
  label: string;
  bg: string; ink: string; muted: string;
  field: string; onField: string;
  accent: string; onAccent: string;
  /** Artwork colours, see art/objects.ts. */
  a: string; b: string; c: string; p: string; d: string;
}
export interface FontFace { family: string; file: string; weight: string; cjk?: boolean }
export interface Direction {
  id: DirectionId;
  label: string;
  summary: string;
  /** Display and body stacks. The first two families are embedded, the rest are fallbacks on the visitor's device. */
  display: string;
  body: string;
  faces: FontFace[];
  palettes: Palette[];
  industries: string[];
}
const pal = (id: string, label: string, base: [string, string, string], field: [string, string], accent: [string, string], art: [string, string, string, string, string]): Palette => ({
  id, label, bg: base[0], ink: base[1], muted: base[2], field: field[0], onField: field[1], accent: accent[0], onAccent: accent[1], a: art[0], b: art[1], c: art[2], p: art[3], d: art[4]
});
const face = (family: string, file: string, weight = '400', cjk = false): FontFace => ({ family, file, weight, cjk });
const SANS_SC = [face('Sans SC', 'noto-sans-sc-400', '400', true), face('Sans SC', 'noto-sans-sc-700', '700', true)];

export const DIRECTIONS: Direction[] = [
  {
    id: 'folio', label: 'Folio', summary: 'A quiet magazine. Large serif headlines, a painted still life and services set like an index.',
    display: "'Gloock','Serif SC','Songti SC','Noto Serif CJK SC',Georgia,serif", body: "'Instrument Sans','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif",
    faces: [face('Gloock', 'gloock'), face('Instrument Sans', 'instrument-sans', '400 700'), face('Serif SC', 'noto-serif-sc-500', '400 500', true), ...SANS_SC],
    palettes: [
      pal('garden', 'Garden', ['#ffffff', '#14211b', '#55625b'], ['#c5d9c9', '#14211b'], ['#1c5a40', '#ffffff'], ['#1f5f45', '#7ca287', '#e0714a', '#fbf6ea', '#15231c']),
      pal('shell', 'Shell', ['#ffffff', '#24171a', '#6b5a5d'], ['#f2cfc4', '#24171a'], ['#9c2b34', '#ffffff'], ['#a8323b', '#e59a86', '#2f5d62', '#fff7f0', '#2a181b']),
      pal('harbour', 'Harbour', ['#ffffff', '#0f2236', '#51606f'], ['#b9d4ea', '#0f2236'], ['#14508f', '#ffffff'], ['#1b5a9c', '#7fa9cf', '#f0a03c', '#fbfaf3', '#0f2236']),
      pal('butter', 'Butter', ['#ffffff', '#272211', '#635c46'], ['#f3dc85', '#272211'], ['#6a4d00', '#ffffff'], ['#c4512d', '#e3a93a', '#36624f', '#fffaea', '#2b2412'])
    ],
    industries: ['legal', 'events', 'interior', 'fashion', 'gifts', 'finance', 'professional', 'travel']
  },
  {
    id: 'billboard', label: 'Billboard', summary: 'Loud and direct. One flat colour, giant condensed type and an object too big for the page.',
    display: "'Big Shoulders','Huangyou','Sans SC','PingFang SC','Noto Sans CJK SC',Impact,sans-serif", body: "'Archivo','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif",
    faces: [face('Big Shoulders', 'big-shoulders-900', '900'), face('Archivo', 'archivo', '400 700'), face('Huangyou', 'zcool-qingke-huangyou', '400 900', true), ...SANS_SC],
    palettes: [
      pal('sun', 'Sun', ['#ffcb1f', '#17130a', '#4a3f16'], ['#d63216', '#ffffff'], ['#17130a', '#ffcb1f'], ['#e2381b', '#f58a1f', '#1a56c4', '#fff8e3', '#17130a']),
      pal('chilli', 'Chilli', ['#ff5232', '#1c0a05', '#3f150b'], ['#ffd0dc', '#1c0a05'], ['#1c0a05', '#ffffff'], ['#1d3fa8', '#ffb3c7', '#ffd23e', '#fff4ea', '#1c0a05']),
      pal('court', 'Court', ['#1a4fd6', '#ffffff', '#e4ebff'], ['#ffd52e', '#0c1c4d'], ['#ffffff', '#0c1c4d'], ['#ff5a36', '#7fb2ff', '#ffd52e', '#ffffff', '#0c1c4d']),
      pal('pandan', 'Pandan', ['#0c7a50', '#ffffff', '#e2f5ea'], ['#ffc3d6', '#08311f'], ['#ffffff', '#08311f'], ['#ffc42e', '#79c79a', '#ff6a4d', '#fffbef', '#08311f'])
    ],
    industries: ['fitness', 'entertainment', 'automotive', 'cardealer', 'printing', 'electronics']
  },
  {
    id: 'clear', label: 'Clear', summary: 'Calm and practical. White space, a geometric mosaic and the booking step within reach.',
    display: "'Figtree','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif", body: "'Figtree','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif",
    faces: [face('Figtree', 'figtree', '400 800'), ...SANS_SC],
    palettes: [
      pal('lagoon', 'Lagoon', ['#ffffff', '#0b2b33', '#4a6268'], ['#0d5c66', '#ffffff'], ['#0b6b76', '#ffffff'], ['#0f7c88', '#8fd0cf', '#ff8a5c', '#fdf4e3', '#0b2b33']),
      pal('iris', 'Cornflower', ['#ffffff', '#101f45', '#4d597a'], ['#1c46b8', '#ffffff'], ['#1f4fd0', '#ffffff'], ['#2a5be0', '#a9c4ff', '#ffb62e', '#fff6e2', '#101f45']),
      pal('melon', 'Melon', ['#ffffff', '#3a1420', '#73505a'], ['#b8294a', '#ffffff'], ['#c02b4e', '#ffffff'], ['#d8456a', '#ffc2b8', '#2f8f78', '#fff3e4', '#3a1420']),
      pal('fern', 'Fern', ['#ffffff', '#14291a', '#4e6153'], ['#1f6b3a', '#ffffff'], ['#23743f', '#ffffff'], ['#2c8a4b', '#b5dda0', '#f7b32b', '#fdf8e4', '#14291a'])
    ],
    industries: ['dental', 'clinic', 'veterinary', 'pharmacy', 'childcare', 'education', 'homeservices']
  },
  {
    id: 'nocturne', label: 'Nocturne', summary: 'Evening light. A single object on a stage, fine lettering and a menu-card list.',
    display: "'Italiana','Serif SC','Songti SC','Noto Serif CJK SC',Didot,Georgia,serif", body: "'Crimson Pro','Serif SC','Songti SC','Noto Serif CJK SC',Georgia,serif",
    faces: [face('Italiana', 'italiana'), face('Crimson Pro', 'crimson-pro', '300 600'), face('Serif SC', 'noto-serif-sc-500', '300 600', true)],
    palettes: [
      pal('mulberry', 'Mulberry', ['#1d0c14', '#f6e6e4', '#cdaeb2'], ['#3a1626', '#f6e6e4'], ['#f0b7a6', '#1d0c14'], ['#b8475f', '#7d3850', '#f0b7a6', '#f9e7dc', '#3a1a28']),
      pal('forest', 'Night forest', ['#0a1712', '#e9efe2', '#a9bcae'], ['#132a20', '#e9efe2'], ['#cbdc9c', '#0a1712'], ['#4d8a63', '#2f5d49', '#cbdc9c', '#f2f1da', '#17332a']),
      pal('tide', 'Night tide', ['#07161d', '#e4f0f1', '#9fb8bf'], ['#0f2b36', '#e4f0f1'], ['#a9dcd6', '#07161d'], ['#3d8794', '#275766', '#f1c9a5', '#eef5ee', '#12333f']),
      pal('cacao', 'Cacao', ['#1a100c', '#f4e9df', '#c9b2a2'], ['#33201a', '#f4e9df'], ['#ecc7ad', '#1a100c'], ['#a9634a', '#6e4234', '#ecc7ad', '#f8ecdd', '#38231c'])
    ],
    industries: ['spa', 'beauty', 'hotel']
  },
  {
    id: 'kakilima', label: 'Kaki lima', summary: 'A walk past the shophouses. Painted shutters, patterned tiles and the name on the signboard.',
    display: "'Caprasimo','Serif SC Heavy','Songti SC','Noto Serif CJK SC',Georgia,serif", body: "'Karla','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif",
    faces: [face('Caprasimo', 'caprasimo'), face('Karla', 'karla', '400 700'), face('Serif SC Heavy', 'noto-serif-sc-900', '400 900', true), ...SANS_SC],
    palettes: [
      pal('teal', 'Teal shutters', ['#fdf6e6', '#22302c', '#56635d'], ['#0f6b62', '#fff8e8'], ['#c23b22', '#ffffff'], ['#12756b', '#f2b84b', '#dd5a3c', '#fff8e8', '#22302c']),
      pal('rose', 'Rose plaster', ['#fff5ee', '#3a1f27', '#745560'], ['#a8324a', '#fff5ee'], ['#1d6a5a', '#ffffff'], ['#b93a55', '#f3b9a7', '#2b8472', '#fff5ee', '#3a1f27']),
      pal('indigo', 'Indigo blinds', ['#fbf5e4', '#1b2547', '#535c78'], ['#22408f', '#fff6df'], ['#b8431f', '#ffffff'], ['#294ba6', '#f0bd52', '#dc6238', '#fff6df', '#1b2547']),
      pal('lime', 'Lime wash', ['#fcf8e8', '#25301b', '#5a644d'], ['#3f6b2a', '#fcf8e8'], ['#b0371f', '#ffffff'], ['#4c7d33', '#f0c24e', '#d95734', '#fcf8e8', '#25301b'])
    ],
    industries: ['restaurant', 'cafe', 'catering', 'grocery', 'furniture']
  },
  {
    id: 'workshop', label: 'Workshop', summary: 'A drawing sheet. Drafted parts with call-outs, ruled tables and nothing decorative.',
    display: "'Barlow Condensed','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif", body: "'Barlow','Sans SC','PingFang SC','Noto Sans CJK SC','Microsoft YaHei',system-ui,sans-serif",
    faces: [face('Barlow Condensed', 'barlow-condensed-600', '600'), face('Barlow', 'barlow-400', '400'), face('Barlow', 'barlow-600', '600'), ...SANS_SC],
    palettes: [
      pal('signal', 'Signal orange', ['#f3f4f1', '#14181c', '#50575e'], ['#ff6b1a', '#14181c'], ['#14181c', '#ffffff'], ['#f3f4f1', '#f3f4f1', '#ff6b1a', '#ffffff', '#14181c']),
      pal('drafting', 'Drafting blue', ['#1846b4', '#ffffff', '#dbe5ff'], ['#ffffff', '#12337f'], ['#ffe04a', '#12337f'], ['#1846b4', '#1846b4', '#ffe04a', '#2456cc', '#ffffff']),
      pal('safety', 'Safety yellow', ['#ffffff', '#1a1a17', '#57574f'], ['#ffd400', '#1a1a17'], ['#1a1a17', '#ffffff'], ['#ffffff', '#ffffff', '#ffd400', '#ffffff', '#1a1a17']),
      pal('oxide', 'Red oxide', ['#efefec', '#2a1310', '#66504c'], ['#b3341f', '#ffffff'], ['#b3341f', '#ffffff'], ['#efefec', '#efefec', '#e58a72', '#ffffff', '#2a1310'])
    ],
    industries: ['renovation', 'manufacturing', 'hardware', 'logistics', 'realestate']
  }
];
export const directionById = Object.fromEntries(DIRECTIONS.map((d) => [d.id, d])) as Record<DirectionId, Direction>;
export const paletteOf = (direction: DirectionId, id: string): Palette => directionById[direction].palettes.find((p) => p.id === id) ?? directionById[direction].palettes[0]!;
export const suggestedDirection = (industry: string | null | undefined): DirectionId => DIRECTIONS.find((d) => d.industries.includes(industry ?? ''))?.id ?? 'folio';
