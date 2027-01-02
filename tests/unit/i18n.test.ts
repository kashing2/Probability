import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import ts from 'typescript';
import { describe, expect, it } from 'vitest';
import { pickLocale, translator } from '@/lib/i18n';
import { ZH } from '@/lib/i18n/zh';

const tr = translator('zh');
const walk = (dir: string): string[] => readdirSync(dir).flatMap((f) => { const p = join(dir, f); return statSync(p).isDirectory() ? walk(p) : /\.tsx?$/.test(f) ? [p] : []; });
const gaps = (s: string) => [...new Set(s.match(/\{\d\}/g) ?? [])].sort();

/** Every literal handed to `tr`, `tr.rich` or `pageTitle`. */
function keys() {
  const found = new Map<string, string>();
  for (const file of [...walk('src/components'), ...walk('src/app')]) {
    const source = ts.createSourceFile(file, readFileSync(file, 'utf8'), ts.ScriptTarget.Latest, true, file.endsWith('x') ? ts.ScriptKind.TSX : ts.ScriptKind.TS);
    const collect = (n: ts.Node): void => {
      if (ts.isStringLiteralLike(n)) found.set(n.text, file);
      else if (ts.isConditionalExpression(n)) { collect(n.whenTrue); collect(n.whenFalse); }
      else if (ts.isParenthesizedExpression(n)) collect(n.expression);
      else if (ts.isBinaryExpression(n) && n.operatorToken.kind !== ts.SyntaxKind.PlusToken) collect(n.right);
    };
    const visit = (n: ts.Node): void => {
      if (ts.isCallExpression(n) && /^(tr|tr\.rich|pageTitle)$/.test(n.expression.getText(source)) && n.arguments[0]) collect(n.arguments[0]);
      ts.forEachChild(n, visit);
    };
    visit(source);
  }
  return found;
}

describe('the Chinese interface', () => {
  it('has an entry for every text the interface asks for', () => {
    const known = new Set(Object.keys(ZH).map((k) => k.toLowerCase()));
    const found = keys();
    expect(found.size).toBeGreaterThan(1000);
    expect([...found].filter(([k]) => /[a-z]{2}/i.test(k.replace(/\{\d\}/g, '')) && !known.has(k.toLowerCase()) && k !== 'Klinik ABC')).toEqual([]);
  });

  it('never asks for a gap that the English text does not have', () => {
    expect(Object.entries(ZH).filter(([k, v]) => gaps(v).some((g) => !gaps(k).includes(g)))).toEqual([]);
  });

  it('keeps the promises about scores and sending', () => {
    expect(ZH['The score ranks evidence of a need we can help with. It is not a chance of purchase. Weights can be changed in Settings.']).toContain('不是购买的机率');
    expect(ZH['Nothing is sent. You approve the text, then send it from your own app.']).toContain('不会发送');
  });

  it('reads stored findings, reasons and errors in Chinese, with their numbers', () => {
    expect(tr('Mobile score 42 of 100.')).toBe('手机体验 42 分（满分 100）。');
    expect(tr('The copyright notice shows 2017, 9 years ago.')).toBe('版权年份是 2017，已是 9 年前。');
    expect(tr('7 of 28 buttons and links show smaller than 24 by 24 px on a phone.')).toBe('28 个按钮和链接中有 7 个在手机上小于 24 x 24 像素。');
    expect(tr('The network this server runs on does not allow connections to a.my (proxy answered 403). This says nothing about the website itself. Open it in your own browser to check.')).not.toMatch(/network|itself|browser/);
  });

  it('leaves names and unknown text alone', () => {
    expect(tr('Restoran Ali Maju')).toBe('Restoran Ali Maju');
    expect(tr('Tan, Lim and Partners')).toBe('Tan, Lim and Partners');
    expect(tr(null)).toBe('');
    expect(translator('en')('Mobile score 42 of 100.')).toBe('Mobile score 42 of 100.');
  });

  it('follows the choice first and the browser second', () => {
    expect(pickLocale('en', 'zh-CN,zh;q=0.9')).toBe('en');
    expect(pickLocale(undefined, 'zh-CN,zh;q=0.9')).toBe('zh');
    expect(pickLocale(undefined, 'ms-MY,en;q=0.9,zh;q=0.5')).toBe('en');
    expect(pickLocale('xx', null)).toBe('en');
  });
});
