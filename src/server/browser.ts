import { chromium, type Browser, type LaunchOptions } from 'playwright';

/**
 * Launches the headless browser used for website tests, screenshots and PDF export.
 * Anything that visits the public web must pass the guarded egress proxy (src/server/net) as `proxy`.
 * Set CHROMIUM_PATH when the browser is not the one Playwright installs.
 * CHROMIUM_SANDBOX=true turns on Chromium's own sandbox, which needs a non-root user and user namespaces.
 */
export function launchBrowser(o: LaunchOptions = {}): Promise<Browser> {
  return chromium.launch({ executablePath: process.env.CHROMIUM_PATH || undefined, chromiumSandbox: process.env.CHROMIUM_SANDBOX === 'true', ...o, args: ['--disable-dev-shm-usage', ...(o.args ?? [])] });
}
