import type { Metadata } from 'next';
import { cookies, headers } from 'next/headers';
import { LOCALE_COOKIE, pickLocale, translator } from '@/lib/i18n';
import { richTranslator } from '@/lib/i18n/rich';

/** The language of this request. */
export const getLocale = async () => pickLocale((await cookies()).get(LOCALE_COOKIE)?.value, (await headers()).get('accept-language'));
/** The server's counterpart of `useTr`, for pages that render without a client component. */
export const getTr = async () => richTranslator(await getLocale());
export const pageTitle = async (title: string): Promise<Metadata> => ({ title: translator(await getLocale())(title) });
