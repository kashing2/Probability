import type { ServiceId } from './taxonomy';

/**
 * KODE Studio's own price ranges, copied from the studio website's quotation catalogue
 * (src/content/services.ts, 30 December 2026). MYR. Organisations can override them in Settings.
 */
export interface CatalogueItem {
  id: string;
  service: ServiceId;
  name: { en: string; zh: string; ms: string };
  low: number;
  high: number;
  weeks: [number, number];
}
const c = (id: string, service: ServiceId, en: string, zh: string, ms: string, low: number, high: number, w1: number, w2: number): CatalogueItem => ({
  id, service, name: { en, zh, ms }, low, high, weeks: [w1, w2]
});

export const CATALOGUE: CatalogueItem[] = [
  c('landing', 'website', 'Landing page', '单页网站', 'Laman pendaratan', 699, 1500, 1, 2),
  c('corporate', 'website', 'Corporate website', '企业官网', 'Laman web korporat', 1999, 4500, 2, 4),
  c('booking', 'booking', 'Booking website', '预约网站', 'Laman web tempahan', 2999, 6500, 3, 6),
  c('ecommerce', 'ecommerce', 'Online store', '电商网站', 'Kedai dalam talian', 3500, 8500, 4, 8),
  c('webapp', 'custom', 'Custom web application', '定制网页应用', 'Aplikasi web tersuai', 4999, 15000, 6, 14),
  c('app-mvp', 'app', 'Mobile app, first version', '手机 App 第一版', 'Aplikasi mudah alih versi pertama', 5000, 12000, 6, 10),
  c('app-commerce', 'app', 'Ordering or booking app', '点单或预约 App', 'Aplikasi pesanan atau tempahan', 9000, 22000, 8, 14),
  c('internal', 'system', 'Internal tool', '内部小工具', 'Alat dalaman', 2000, 5000, 3, 5),
  c('crm', 'system', 'Customer or booking management system', '客户或预约管理系统', 'Sistem pengurusan pelanggan atau tempahan', 3500, 8500, 4, 8),
  c('ops', 'dashboard', 'Operations and inventory dashboard', '营运与库存管理后台', 'Papan pemuka operasi dan inventori', 6000, 18000, 6, 14),
  c('automation', 'ai', 'Workflow automation', '流程自动化', 'Automasi aliran kerja', 1000, 3200, 1, 3),
  c('assistant', 'ai', 'AI assistant or chatbot', 'AI 助理或聊天机器人', 'Pembantu AI atau chatbot', 1800, 5500, 2, 5),
  c('uiux', 'design', 'UI/UX redesign', 'UI/UX 重新设计', 'Reka bentuk semula UI/UX', 500, 1500, 1, 2)
];
export const SERVICE_LABEL: Record<ServiceId, { en: string; zh: string; ms: string }> = {
  website: { en: 'Website', zh: '网站开发', ms: 'Laman web' },
  app: { en: 'Mobile app', zh: '手机 App', ms: 'Aplikasi mudah alih' },
  system: { en: 'Business system', zh: '企业管理系统', ms: 'Sistem perniagaan' },
  dashboard: { en: 'Admin dashboard', zh: '管理后台', ms: 'Papan pemuka' },
  ai: { en: 'AI automation', zh: 'AI 自动化', ms: 'Automasi AI' },
  ecommerce: { en: 'E-commerce', zh: '电商', ms: 'E-dagang' },
  booking: { en: 'Booking system', zh: '预约系统', ms: 'Sistem tempahan' },
  custom: { en: 'Custom software', zh: '定制软件', ms: 'Perisian tersuai' },
  design: { en: 'UI/UX design', zh: 'UI/UX 设计', ms: 'Reka bentuk UI/UX' }
};
export const SERVICE_IDS = Object.keys(SERVICE_LABEL) as ServiceId[];
export const itemById = new Map(CATALOGUE.map((x) => [x.id, x]));
