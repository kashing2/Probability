'use client';
import { useEffect } from 'react';
import { useTr } from '@/components/i18n';
import { Button } from '@/components/ui';

export default function PageError({ error, reset }: { error: Error; reset: () => void }) {
  const tr = useTr();
  useEffect(() => console.error(error), [error]);
  return (
    <main role="alert" className="flex min-h-[60dvh] flex-col items-center justify-center gap-3 px-6 text-center">
      <h1 className="text-xl">{tr('This page could not be shown')}</h1>
      <p className="text-sm text-fg-2">{tr('Your data is safe. Try again, or reload the page.')}</p>
      <Button variant="primary" className="mt-2" onClick={reset}>{tr('Try again')}</Button>
    </main>
  );
}
