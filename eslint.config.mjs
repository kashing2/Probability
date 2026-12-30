import next from 'eslint-config-next/core-web-vitals';
import ts from 'eslint-config-next/typescript';

const config = [
  { ignores: ['.next*/**', 'node_modules/**', 'var/**', 'next-env.d.ts', 'coverage/**'] },
  ...next,
  ...ts,
  { rules: { '@next/next/no-img-element': 'off', '@typescript-eslint/no-unused-vars': ['error', { argsIgnorePattern: '^_', varsIgnorePattern: '^_' }] } }
];
export default config;
