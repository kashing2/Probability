import { TZ } from './format';

/** Malaysia has used UTC+8 without daylight saving since 1982, so a fixed offset is exact. */
const OFFSET = '+08:00';
export const DAY = 864e5;

/** Calendar day in Kuala Lumpur, as YYYY-MM-DD. */
export const klDay = (d: string | Date | number = new Date()) => new Date(d).toLocaleDateString('en-CA', { timeZone: TZ });
export const klTime = (d: string | Date) => new Date(d).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: TZ });
/** Value for <input type="datetime-local">, always Kuala Lumpur time whatever the browser is set to. */
export const toInput = (d: string | Date) => `${klDay(d)}T${klTime(d)}`;
/** "2026-12-31T10:00" typed by the user, as an exact instant. */
export const fromInput = (v: string) => new Date(`${v.slice(0, 16)}:00${OFFSET}`).toISOString();
export const startOfDay = (day: string) => new Date(`${day}T00:00:00${OFFSET}`);
export const addDays = (day: string, n: number) => new Date(Date.parse(`${day}T00:00:00Z`) + n * DAY).toISOString().slice(0, 10);
/** Whole calendar days from a to b. Positive when b is later. */
export const daysBetween = (a: string | Date, b: string | Date) => Math.round((Date.parse(klDay(b)) - Date.parse(klDay(a))) / DAY);
/** 0 = Monday. */
export const weekday = (day: string) => (new Date(`${day}T00:00:00Z`).getUTCDay() + 6) % 7;
export const weekStart = (day: string) => addDays(day, -weekday(day));
/** Six full weeks covering the month that contains `day`. */
export function monthGrid(day: string) {
  const first = weekStart(`${day.slice(0, 7)}-01`);
  return Array.from({ length: 42 }, (_, k) => addDays(first, k));
}
export const addMonths = (day: string, n: number) => {
  const [y, m] = day.split('-').map(Number) as [number, number];
  return new Date(Date.UTC(y, m - 1 + n, 1)).toISOString().slice(0, 10);
};
export const dayLabel = (day: string, o: Intl.DateTimeFormatOptions = { weekday: 'short', day: 'numeric', month: 'short' }) => startOfDay(day).toLocaleDateString('en-GB', { ...o, timeZone: TZ });
export function relativeDay(d: string | Date, now: string | Date = new Date()) {
  const n = daysBetween(now, d);
  return n === 0 ? 'Today' : n === 1 ? 'Tomorrow' : n === -1 ? 'Yesterday' : n < 0 ? `${-n} days ago` : n < 7 ? `In ${n} days` : dayLabel(klDay(d));
}
