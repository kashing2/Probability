import type { Bbox } from './overture';

/** Adding a country is one entry here, plus search words for its languages in src/lib/taxonomy.ts if they are new. */
export const COUNTRIES: Record<string, { name: string; bbox: Bbox; neighbours: string[]; currency: string; timezone: string }> = {
  MY: { name: 'Malaysia', bbox: [99.5, 0.8, 119.4, 7.5], neighbours: ['SG', 'TH', 'ID', 'BN', 'PH'], currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' },
  SG: { name: 'Singapore', bbox: [103.55, 1.13, 104.15, 1.5], neighbours: ['MY', 'ID'], currency: 'SGD', timezone: 'Asia/Singapore' },
  BN: { name: 'Brunei', bbox: [114.0, 4.0, 115.4, 5.1], neighbours: ['MY'], currency: 'BND', timezone: 'Asia/Brunei' }
};
