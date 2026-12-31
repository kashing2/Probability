import { describe, expect, it } from 'vitest';
import { deckFindings, renderDeck } from '@/lib/concepts/deck';
import { buildContent, conceptContent, DIRECTIONS, findClaims, LANGS, renderConcept, shortName, texts, type ConceptFacts, type RenderOptions } from '@/lib/concepts';
import { unknownNames } from '@/lib/concepts/guard';
import { INDUSTRIES } from '@/lib/taxonomy';
import { mergeCopy } from '@/server/concepts/ai';
import { conceptCsp } from '@/server/concepts/page';

const facts = (o: Partial<ConceptFacts> = {}): ConceptFacts => ({ id: '11111111-1111-4111-8111-111111111111', name: 'Klinik Pergigian Contoh Sdn. Bhd.', city: 'Ipoh', state: 'Perak', address: '12, Jalan Contoh', phone: '+60 5-200 0000', email: null, hours: null, whatsapp: null, industry: 'dental', isSample: false, ...o });
const opts = (o: Partial<RenderOptions> = {}): RenderOptions => ({ direction: 'folio', language: 'en', org: 'KODE Studio', facts: facts(), mode: 'public', ...o });
const all = INDUSTRIES.flatMap((i) => LANGS.map((language) => ({ industry: i.id, language })));
const visible = (html: string) => html.replace(/<(style|script)>[\s\S]*?<\/\1>/g, '').replace(/<[^>]+>/g, ' ');

describe('starting copy', () => {
  it('claims nothing for any trade in any language, and always leaves the story to the owner', () => {
    expect(INDUSTRIES.length).toBeGreaterThan(30);
    for (const { industry, language } of all) {
      const c = buildContent(facts({ industry }), language);
      expect(conceptContent.safeParse(c).success, `${industry} ${language}`).toBe(true);
      expect(findClaims(c), `${industry} ${language}`).toEqual([]);
      expect(c.about.story, `${industry} ${language}`).toMatch(/^\[\[.+\]\]$/);
      for (const { text } of texts(c)) expect(text, `${industry} ${language}`).not.toMatch(/[—!！]|\p{Extended_Pictographic}/u);
    }
  });

  it('notices the claims a person or a model might add', () => {
    const c = buildContent(facts(), 'en');
    for (const title of ['The best dentist in Ipoh', 'Trusted for decades', 'Open since 1998', 'Award-winning care', 'Certified specialists', 'Results guaranteed', 'Free consultation', 'From RM80', 'Loved in our reviews', '全马最好的诊所', '十年口碑', '保证无痛', 'Klinik terbaik di Ipoh', 'Diiktiraf KKM', 'Meet Dr. Tan'])
      expect(findClaims({ ...c, hero: { ...c.hero, title } }), title).toHaveLength(1);
    // A placeholder asks a question, so it may mention anything.
    expect(findClaims({ ...c, hero: { ...c.hero, title: '[[Since which year? Any award?]]' } })).toEqual([]);
  });

  it('shortens names without inventing any part of them', () => {
    expect(shortName('Klinik Pergigian Contoh Sdn. Bhd.', 'en')).toBe('Klinik Pergigian Contoh');
    expect(shortName('Kedai Kopi Contoh 示范茶室', 'zh')).toBe('示范茶室');
    expect(shortName('Kedai Kopi Contoh 示范茶室', 'ms')).toBe('Kedai Kopi Contoh');
    expect(shortName('SDN BHD', 'en')).toBe('SDN BHD');
  });
});

describe('AI wording', () => {
  const base = buildContent(facts(), 'en');
  const same = { hero: { title: base.hero.title, text: base.hero.text }, about: { title: base.about.title, text: base.about.text }, services: base.services.items };
  it('is taken sentence by sentence, and only when it states nothing we do not know', () => {
    const r = mergeCopy(base, { ...same, hero: { title: 'Teeth, looked after quietly', text: 'Trusted by 5,000 patients since 1998.' }, about: { title: 'Ask for Doctor Lim', text: 'A visit starts with a look and a plain answer.' } }, facts());
    expect(r.content.hero.title).toBe('Teeth, looked after quietly');
    expect(r.content.hero.text).toBe(base.hero.text);
    expect(r.content.about.title).toBe(base.about.title);
    expect(r.content.about.text).toBe('A visit starts with a look and a plain answer.');
    expect(r.content.about.story).toBe(base.about.story);
  });
  it('cannot name people or places that are not in the record', () => {
    expect(unknownNames('Come and see Aminah at the clinic near Tesco', ['Klinik Contoh', 'Ipoh'])).toEqual(['Aminah', 'Tesco']);
    expect(unknownNames('A clinic in Ipoh', ['Klinik Contoh', 'Ipoh'])).toEqual([]);
  });
});

describe('the rendered page', () => {
  it('says that it is an unofficial proposal, in every direction, language and trade', () => {
    for (const d of DIRECTIONS)
      for (const { industry, language } of all) {
        const f = facts({ industry });
        const html = renderConcept(buildContent(f, language, d.id), opts({ direction: d.id, language, facts: f }));
        const label = /<aside class="label"[^>]*>([^<]+)<\/aside>/.exec(html)?.[1] ?? '';
        expect(label, `${d.id} ${industry} ${language}`).toContain('KODE Studio');
        expect(label).toContain('Klinik Pergigian Contoh Sdn. Bhd.');
        expect(label).toMatch({ en: /Unofficial design proposal.*Not the website of/, zh: /非官方设计提案.*并非/, ms: /tidak rasmi.*Bukan laman web/ }[language]);
        expect(html).toContain('noindex');
        // Self-contained: no address of anything to load. Links to maps and WhatsApp are only followed when tapped.
        expect(html.replace(/<a [^>]*>/g, '')).not.toMatch(/https?:\/\/(?!www\.w3\.org)/);
        expect(html, 'an inline style would be blocked by the content policy').not.toMatch(/<[^>]+ style=/);
      }
  });

  it('shows numbers only when they are in the record', () => {
    const f = facts({ address: null, phone: null });
    for (const d of DIRECTIONS)
      for (const language of LANGS) {
        const text = visible(renderConcept(buildContent(f, language, d.id), opts({ direction: d.id, language, facts: f })));
        // Step and row numbers, and the 2 to 6 guests of a table form, are part of the interface.
        expect(text.match(/\d{2,}/g) ?? [], `${d.id} ${language}`).toEqual([]);
        expect(text).toMatch({ en: /to be confirmed by the owner/, zh: /待店主确认/, ms: /untuk disahkan oleh pemilik/ }[language]);
      }
  });

  it('keeps hostile names, facts and text inert', () => {
    const evil = `"><img src=x onerror=alert(1)><script>alert(2)</script></style></title>{{x}}'`;
    const f = facts({ name: evil, address: evil, phone: '0123" onclick="alert(3)', hours: evil, city: evil, whatsapp: 'javascript:alert(4)' });
    for (const d of DIRECTIONS) {
      const c = buildContent(f, 'en', d.id);
      const html = renderConcept({ ...c, brand: evil.slice(0, 60), hero: { ...c.hero, title: evil, cta: '<b>x</b>' }, services: { ...c.services, items: [{ name: evil.slice(0, 60), text: `[[${evil}]]` }] } }, opts({ direction: d.id, facts: f, org: evil }));
      expect(html.match(/<script/g), d.id).toHaveLength(1);
      expect(html.match(/<\/style>/g), d.id).toHaveLength(1);
      expect(html, d.id).not.toMatch(/<img|<b>x|javascript:/);
      expect(html.replace(/<script>[\s\S]*<\/script>/, ''), d.id).not.toMatch(/<[a-z][^<>]*\son\w+=/i);
    }
  });

  it('has a policy that only allows its own style and script, and sends nothing', () => {
    const html = renderConcept(buildContent(facts(), 'en'), opts());
    const csp = conceptCsp(html, "'none'");
    expect(csp).toMatch(/default-src 'none'; style-src 'sha256-[\w+/=]+'; script-src 'sha256-[\w+/=]+'/);
    expect(csp).toContain("form-action 'none'");
    expect(csp).not.toMatch(/unsafe|allow-same-origin/);
    expect(html).not.toMatch(/fetch\(|XMLHttpRequest|sendBeacon|localStorage|document\.cookie/);
  });

  it('uses colours that can be read', () => {
    const lum = (h: string) => [1, 3, 5].map((k) => parseInt(h.slice(k, k + 2), 16) / 255).map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)).reduce((n, v, k) => n + v * [0.2126, 0.7152, 0.0722][k]!, 0);
    const ratio = (a: string, b: string) => { const [x, y] = [lum(a), lum(b)].sort((m, n) => n - m) as [number, number]; return (x + 0.05) / (y + 0.05); };
    for (const d of DIRECTIONS)
      for (const p of d.palettes)
        for (const [name, fg, bg] of [['ink', p.ink, p.bg], ['muted', p.muted, p.bg], ['field', p.onField, p.field], ['accent', p.onAccent, p.accent]] as const) expect(ratio(fg, bg), `${d.id} ${p.id} ${name}`).toBeGreaterThanOrEqual(4.5);
  });
});

describe('the presentation', () => {
  const findings = [
    { id: 'whatsapp_link', area: 'conversion', status: 'warn', title: '', detail: 'No WhatsApp link was found on the home page.', value: null }, { id: 'mobile_overflow', area: 'mobile', status: 'fail', title: '', detail: 'Too wide.', value: 980 },
    { id: 'viewport_meta', area: 'mobile', status: 'fail', title: '', detail: 'No viewport.', value: false }, { id: 'copyright_year', area: 'design', status: 'fail', title: '', detail: '2014.', value: 2014 },
    { id: 'https', area: 'availability', status: 'pass', title: '', detail: 'Secure.', value: true }, { id: 'booking', area: 'conversion', status: 'unknown', title: '', detail: 'Did not run.', value: null }
  ] as Parameters<typeof deckFindings>[0];
  it('repeats measured problems only, failures first, and never a check that passed or did not run', () => {
    expect(deckFindings(findings, 'en')).toEqual(['Too wide.', '2014.', 'No WhatsApp link was found on the home page.']);
    expect(deckFindings(findings, 'zh')).toHaveLength(3);
    expect(deckFindings(findings, 'ms').join(' ')).toContain('2014');
  });
  it('carries the label on every page and says nothing about a website nobody has looked for', () => {
    const f = facts();
    const html = renderDeck({ content: buildContent(f, 'en'), direction: 'clear', language: 'en', org: 'KODE Studio', author: null, facts: f, date: new Date(), shots: { desktop: 'data:,', beside: 'data:,', full: 'data:,', phones: ['data:,'] }, site: null, noWebsite: null, items: [{ id: 'booking', name: 'Booking website', low: 2999, high: 6500, weeks: [3, 6] }] });
    expect(html.match(/<footer>Unofficial design proposal by KODE Studio\. Not the website of/g)).toHaveLength(html.match(/<section/g)!.length);
    expect(html).not.toMatch(/found no website|What we saw|Today, and/);
    expect(html).toContain('This is an estimate, not a quotation.');
  });
});
