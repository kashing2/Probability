/** Words for one trade: hero, services, about. Suggestions typical of the trade, never statements about a particular business. */
export interface Pack {
  title: string;
  text: string;
  about: string;
  aboutText: string;
  items: [name: string, text: string][];
}
export const p = (title: string, text: string, about: string, aboutText: string, ...items: [string, string][]): Pack => ({ title, text, about, aboutText, items });
