export const TZ = 'Asia/Kuala_Lumpur';
export const money = (n: number | null | undefined, currency = 'MYR') =>
  n == null ? 'n/a' : currency === 'MYR' ? `RM${Math.round(n).toLocaleString('en-MY')}` : new Intl.NumberFormat('en', { style: 'currency', currency, maximumFractionDigits: 0 }).format(n);
export const moneyRange = (a: number | null | undefined, b: number | null | undefined, c = 'MYR') => (a == null || b == null ? 'n/a' : `${money(a, c)} to ${money(b, c)}`);
export const num = (n: number) => n.toLocaleString('en-MY');
export const date = (d: string | Date | null | undefined, tz = TZ) => (d ? new Date(d).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: tz }) : 'Never');
export const dateTime = (d: string | Date | null | undefined, tz = TZ) =>
  d ? new Date(d).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', hour12: true, timeZone: tz }) : 'Never';
export function ago(d: string | Date | null | undefined, now = Date.now()) {
  if (!d) return 'never';
  const s = (now - new Date(d).getTime()) / 1000;
  const abs = Math.abs(s);
  const [n, u] = abs < 60 ? [0, 'min'] : abs < 3600 ? [abs / 60, 'min'] : abs < 86400 ? [abs / 3600, 'h'] : abs < 86400 * 60 ? [abs / 86400, 'd'] : [abs / (86400 * 30.4), 'mo'];
  const t = `${Math.round(n as number)} ${u}`;
  return n === 0 ? 'just now' : s < 0 ? `in ${t}` : `${t} ago`;
}
export const percent = (a: number, b: number) => (b ? `${Math.round((a / b) * 100)}%` : 'n/a');

export const STATE_NAMES: Record<string, string> = {
  'MY-01': 'Johor', 'MY-02': 'Kedah', 'MY-03': 'Kelantan', 'MY-04': 'Melaka', 'MY-05': 'Negeri Sembilan', 'MY-06': 'Pahang', 'MY-07': 'Penang', 'MY-08': 'Perak',
  'MY-09': 'Perlis', 'MY-10': 'Selangor', 'MY-11': 'Terengganu', 'MY-12': 'Sabah', 'MY-13': 'Sarawak', 'MY-14': 'Kuala Lumpur', 'MY-15': 'Labuan', 'MY-16': 'Putrajaya'
};
export const stateName = (code: string | null | undefined) => (code ? (STATE_NAMES[code] ?? code) : null);
/** "Ipoh, Perak" without repeating a state that is also the city. */
export const place = (b: { city?: string | null; district?: string | null; state?: string | null }) =>
  [...new Set([b.city ?? b.district, stateName(b.state)].filter(Boolean))].join(', ') || 'Location unknown';
