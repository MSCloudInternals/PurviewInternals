const { test } = require('playwright/test');
const { chromium } = require('playwright');
const { runPurviewBrowserCapture } = require('../../build/capture-purview-browser-endpoints');

async function createPurviewCaptureSession() {
  const browserChannel = process.env.PURVIEW_BROWSER_CHANNEL || 'msedge';
  const headed = process.env.PURVIEW_BROWSER_HEADED === '1';
  const storageState = process.env.PURVIEW_PLAYWRIGHT_STORAGE;
  const browserUserDataDir = process.env.PURVIEW_BROWSER_USER_DATA_DIR;
  const browserProfileDirectory = process.env.PURVIEW_BROWSER_PROFILE_DIRECTORY || 'Default';

  if (browserUserDataDir) {
    const context = await chromium.launchPersistentContext(browserUserDataDir, {
      channel: browserChannel,
      headless: !headed,
      ignoreHTTPSErrors: true,
      args: [
        `--profile-directory=${browserProfileDirectory}`,
      ],
    });

    const page = context.pages()[0] || await context.newPage();
    return { context, page };
  }

  if (!storageState) {
    throw new Error('PURVIEW_PLAYWRIGHT_STORAGE is required when a browser profile is not provided.');
  }

  const browser = await chromium.launch({
    channel: browserChannel,
    headless: !headed,
  });
  const context = await browser.newContext({
    ignoreHTTPSErrors: true,
    storageState,
  });
  const page = await context.newPage();
  return { browser, context, page };
}

test('captures authenticated Purview browser activity', async () => {
  test.setTimeout(process.env.PURVIEW_CAPTURE_INCLUDE_MUTATIONS === '1' ? 600000 : 120000);
  const session = await createPurviewCaptureSession();
  try {
    await runPurviewBrowserCapture({ page: session.page, context: session.context });
  }
  finally {
    await session.context.close();
    if (session.browser) {
      await session.browser.close();
    }
  }
});
