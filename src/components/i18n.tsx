'use client';
import { useRouter } from 'next/navigation';
import { createContext, useContext, type ReactNode } from 'react';
import { HTML_LANG, LOCALE_COOKIE, LOCALES, type Locale } from '@/lib/i18n';
import { richTranslator, type RichTr } from '@/lib/i18n/rich';

export type { RichTr };

const LocaleContext = createContext<Locale>('en');
export const LocaleProvider = ({ locale, children }: { locale: Locale; children: ReactNode }) => <LocaleContext.Provider value={locale}>{children}</LocaleContext.Provider>;
export const useLocale = () => useContext(LocaleContext);

export const useTr = () => richTranslator(useLocale());

/** The choice is kept in a cookie, so the server can already answer in the right language. */
export function useSetLocale() {
  const router = useRouter();
  return (l: Locale) => {
    document.cookie = `${LOCALE_COOKIE}=${l}; path=/; max-age=31536000; samesite=lax`;
    document.documentElement.lang = HTML_LANG[l];
    router.refresh();
  };
}
/** Each language is named in itself, so it can be found by someone who cannot read the current one. */
export function LanguageSwitch({ className }: { className?: string }) {
  const locale = useLocale();
  const set = useSetLocale();
  return (
    <div role="group" aria-label="Language / 语言" className={`inline-flex h-7 rounded-md border border-line-strong p-0.5 ${className ?? ''}`}>
      {LOCALES.map((l) => (
        <button key={l.id} type="button" lang={HTML_LANG[l.id]} aria-pressed={locale === l.id} onClick={() => set(l.id)}
          className={`flex flex-1 items-center justify-center rounded px-2 text-2xs font-medium transition-colors ${locale === l.id ? 'bg-steel text-fg' : 'text-fg-3 hover:text-fg'}`}>
          {l.label}
        </button>
      ))}
    </div>
  );
}
