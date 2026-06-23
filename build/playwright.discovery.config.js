// Minimal Playwright config for maintainer-driven Purview route capture.
const storageState = process.env.PURVIEW_PLAYWRIGHT_STORAGE;
const browserChannel = process.env.PURVIEW_BROWSER_CHANNEL || 'msedge';
const headed = process.env.PURVIEW_BROWSER_HEADED === '1';

module.exports = {
  testDir: '../tests/playwright',
  timeout: 120000,
  fullyParallel: false,
  workers: 1,
  reporter: 'line',
  use: {
    channel: browserChannel,
    headless: !headed,
    ignoreHTTPSErrors: true,
    storageState: storageState || undefined,
  },
};
