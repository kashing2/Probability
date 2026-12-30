'use client';
import { useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { useSWRConfig } from 'swr';
import { useApi } from '@/lib/client';
import type { Member } from '@/lib/types';

/** Reloads every cached request that a change to this lead can affect, wherever it is shown. */
export function useRefresh() {
  const { mutate } = useSWRConfig();
  return useCallback(
    (businessId?: string) =>
      mutate((key) => typeof key === 'string' && ((!!businessId && key.startsWith(`/api/businesses/${businessId}`)) || /^\/api\/(businesses(\?|$)|pipeline|follow-ups|tags|duplicates)/.test(key))),
    [mutate]
  );
}

export function useMembers() {
  const { data } = useApi<{ items: Member[] }>('/api/members');
  return data?.items ?? [];
}

export function useDebounced<T>(value: T, ms = 250) {
  const [v, set] = useState(value);
  useEffect(() => {
    const t = setTimeout(() => set(value), ms);
    return () => clearTimeout(t);
  }, [value, ms]);
  return v;
}

const EVENT = 'scout-pref';
/** A display preference kept in this browser. It falls back quietly where storage is blocked. */
export function usePreference<T>(key: string, fallback: T): [T, (v: T) => void] {
  const raw = useSyncExternalStore(
    (cb) => {
      window.addEventListener(EVENT, cb);
      window.addEventListener('storage', cb);
      return () => { window.removeEventListener(EVENT, cb); window.removeEventListener('storage', cb); };
    },
    () => { try { return localStorage.getItem(key); } catch { return null; } },
    () => null
  );
  let value = fallback;
  if (raw) try { value = JSON.parse(raw) as T; } catch {}
  const set = useCallback((v: T) => {
    try { localStorage.setItem(key, JSON.stringify(v)); } catch {}
    window.dispatchEvent(new Event(EVENT));
  }, [key]);
  return [value, set];
}

/** Desktop and phone layouts differ too much to hide one with CSS, and a list of hundreds of rows should exist once. */
export const useWide = () =>
  useSyncExternalStore(
    (cb) => {
      const m = matchMedia('(min-width: 768px)');
      m.addEventListener('change', cb);
      return () => m.removeEventListener('change', cb);
    },
    () => matchMedia('(min-width: 768px)').matches,
    () => true
  );
