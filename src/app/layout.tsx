import type { Metadata, Viewport } from 'next';
import { GeistMono } from 'geist/font/mono';
import { GeistSans } from 'geist/font/sans';
import './globals.css';

export const metadata: Metadata = {
  title: { default: 'KODE SCOUT', template: '%s | KODE SCOUT' },
  description: 'Lead discovery, website intelligence and sales pipeline by KODE Studio.',
  icons: { icon: '/brand/star.svg', apple: '/brand/apple-touch-icon.png' },
  robots: { index: false, follow: false }
};
export const viewport: Viewport = { themeColor: '#050506', width: 'device-width', initialScale: 1 };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${GeistSans.variable} ${GeistMono.variable}`}>
      <body>{children}</body>
    </html>
  );
}
