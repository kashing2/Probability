import type { Metadata, Viewport } from 'next';
import { GeistMono } from 'geist/font/mono';
import { GeistSans } from 'geist/font/sans';
import { LocaleProvider } from '@/components/i18n';
import { HTML_LANG } from '@/lib/i18n';
import { getLocale } from '@/server/locale';
import './globals.css';

export const metadata: Metadata = {
  title: { default: 'KODE SCOUT', template: '%s | KODE SCOUT' },
  description: 'Lead discovery, website intelligence and sales pipeline by KODE Studio.',
  icons: { icon: '/brand/star.svg', apple: '/brand/apple-touch-icon.png' },
  robots: { index: false, follow: false }
};
export const viewport: Viewport = { themeColor: '#050506', width: 'device-width', initialScale: 1 };

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const locale = await getLocale();
  return (
    <html lang={HTML_LANG[locale]} className={`${GeistSans.variable} ${GeistMono.variable}`}>
      <body><LocaleProvider locale={locale}>{children}</LocaleProvider></body>
    </html>
  );
}
