'use client';
import Link from 'next/link';
import { useTr } from '@/components/i18n';
import { buttonClass } from '@/components/ui';

export default function NotFound() {
  const tr = useTr();
  return (
    <main className="flex min-h-dvh flex-col items-center justify-center gap-3 px-6 text-center">
      <h1 className="text-2xl">{tr('This page does not exist')}</h1>
      <p className="text-sm text-fg-2">{tr('The link may be old, or the record was deleted.')}</p>
      <Link href="/" className={`${buttonClass('primary')} mt-2`}>{tr('Go to Overview')}</Link>
    </main>
  );
}
