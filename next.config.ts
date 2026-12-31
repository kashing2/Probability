import type { NextConfig } from 'next';

const dev = process.env.NODE_ENV !== 'production';
// MAP_STYLE_URL lets an installation use a street-level basemap. Its host is the only external origin the browser may contact.
const mapOrigins = [process.env.MAP_STYLE_URL, ...(process.env.MAP_EXTRA_ORIGINS ?? '').split(',')]
  .filter((u): u is string => !!u?.trim())
  .map((u) => new URL(u.trim()).origin)
  .join(' ');

const csp = [
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline'${dev ? " 'unsafe-eval'" : ''}`,
  "style-src 'self' 'unsafe-inline'",
  `img-src 'self' data: blob: ${mapOrigins}`,
  "font-src 'self' data:",
  `connect-src 'self' ${mapOrigins}${dev ? ' ws:' : ''}`,
  "worker-src 'self' blob:",
  "frame-src 'self'",
  "frame-ancestors 'self'",
  "base-uri 'self'",
  "form-action 'self'",
  "object-src 'none'"
].join('; ');

const config: NextConfig = {
  poweredByHeader: false,
  // This repository has its own AGENTS.md. Next would otherwise append to it on every dev start.
  agentRules: false,
  experimental: { agentUpgrade: false },
  output: 'standalone',
  serverExternalPackages: ['playwright', 'playwright-core', 'postgres', 'axe-core', 'subset-font'],
  distDir: process.env.NEXT_DIST_DIR || '.next',
  async headers() {
    return [
      {
        source: '/:path*',
        headers: [
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
          { key: 'Permissions-Policy', value: 'camera=(), microphone=(), payment=(), geolocation=(self)' },
          { key: 'Strict-Transport-Security', value: 'max-age=31536000' }
        ]
      },
      // The address of a shared concept is a secret, so it is never passed on to another site.
      { source: '/p/:path*', headers: [{ key: 'Referrer-Policy', value: 'no-referrer' }] },
      // Generated concepts (/p/*) and stored files set their own, stricter policy.
      { source: '/((?!p/|api/files/|api/concepts/).*)', headers: [{ key: 'Content-Security-Policy', value: csp }] }
    ];
  }
};
export default config;
