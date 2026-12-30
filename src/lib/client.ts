'use client';
import useSWR, { type SWRConfiguration } from 'swr';

export class ApiError extends Error {
  constructor(public status: number, message: string, public details?: unknown) {
    super(message);
  }
}

/** JSON request to our own API. Throws ApiError with a message that can be shown as is. */
export async function api<T = unknown>(path: string, init: { method?: string; body?: unknown; form?: FormData } = {}): Promise<T> {
  let res: Response;
  try {
    res = await fetch(path, {
      method: init.method ?? (init.body !== undefined || init.form ? 'POST' : 'GET'),
      headers: init.body !== undefined ? { 'content-type': 'application/json' } : undefined,
      body: init.form ?? (init.body !== undefined ? JSON.stringify(init.body) : undefined)
    });
  } catch {
    throw new ApiError(0, 'No connection to the server. Check your network and try again.');
  }
  if (res.status === 401 && !location.pathname.startsWith('/login')) location.assign(`/login?next=${encodeURIComponent(location.pathname + location.search)}`);
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new ApiError(res.status, data?.error ?? `The server responded ${res.status}.`, data?.details);
  return data as T;
}

/** Cached GET. Pass null to skip. */
export const useApi = <T,>(path: string | null, config?: SWRConfiguration<T, ApiError>) => useSWR<T, ApiError>(path, (p: string) => api<T>(p), { revalidateOnFocus: false, keepPreviousData: true, ...config });

export const qs = (o: Record<string, unknown>) => {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(o)) if (v !== undefined && v !== null && v !== '' && !(Array.isArray(v) && !v.length)) p.set(k, Array.isArray(v) ? v.join(',') : String(v));
  const s = p.toString();
  return s ? `?${s}` : '';
};
export const errorText = (e: unknown) => (e instanceof Error ? e.message : 'Something went wrong.');
