import { defineConfig, devices } from '@playwright/test';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const port = process.env.TEST_PORT || '18765';
const baseURL = `http://127.0.0.1:${port}`;
const browser = process.env.TEST_BROWSER || 'chromium';
const iphone = { ...devices['iPhone 16'], viewport: { width: 393, height: 852 } };

export default defineConfig({
  testDir: './tests',
  outputDir: '../../test-results',
  workers: 1,
  timeout: 120_000,
  expect: { timeout: 30_000 },
  reporter: [['list'], ['html', { open: 'never', outputFolder: fileURLToPath(new URL('../../playwright-report/', import.meta.url)) }]],
  use: { baseURL, trace: 'retain-on-failure', screenshot: 'only-on-failure' },
  projects: browser === 'firefox'
    ? [{ name: 'desktop-firefox', use: { ...devices['Desktop Firefox'] } }]
    : browser === 'webkit'
      ? [{ name: 'mobile-webkit', use: iphone }]
      : [{ name: 'mobile-chromium', use: { ...iphone, defaultBrowserType: 'chromium' } }],
  webServer: {
    command: 'node test-server.mjs',
    cwd: fileURLToPath(new URL('.', import.meta.url)),
    url: baseURL + '/api/v1/health',
    timeout: 120_000,
    reuseExistingServer: false,
    env: process.env.TEST_WEB_ROOT ? { TEST_WEB_ROOT: resolve(process.env.TEST_WEB_ROOT) } : {},
  },
});
