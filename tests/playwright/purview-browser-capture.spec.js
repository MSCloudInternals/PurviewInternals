const { test } = require('playwright/test');
const { chromium, selectors } = require('playwright');
const {
  BROWSER_LAUNCH_TIMEOUT_MS,
  getCaptureTimeoutMs,
  launchCaptureProfile,
  loadCaptureInputs,
  registerMutationGridActionSelector,
  runPurviewBrowserCapture,
} = require('../../build/capture-purview-browser-endpoints');

async function createPurviewCaptureSession() {
  const browserChannel = process.env.PURVIEW_BROWSER_CHANNEL || 'msedge';
  const headed = process.env.PURVIEW_BROWSER_HEADED === '1';
  const storageState = process.env.PURVIEW_PLAYWRIGHT_STORAGE;
  const browserUserDataDir = process.env.PURVIEW_BROWSER_USER_DATA_DIR;
  const browserProfileDirectory = process.env.PURVIEW_BROWSER_PROFILE_DIRECTORY || 'Default';

  if (browserUserDataDir) {
    const context = await launchCaptureProfile(chromium, browserUserDataDir, {
      channel: browserChannel,
      headless: !headed,
      timeout: BROWSER_LAUNCH_TIMEOUT_MS,
      ignoreHTTPSErrors: true,
      args: [
        `--profile-directory=${browserProfileDirectory}`,
      ],
    });

    return { context };
  }

  if (!storageState) {
    throw new Error('PURVIEW_PLAYWRIGHT_STORAGE is required when a browser profile is not provided.');
  }

  const browser = await chromium.launch({
    channel: browserChannel,
    headless: !headed,
    timeout: BROWSER_LAUNCH_TIMEOUT_MS,
  });
  const context = await browser.newContext({
    ignoreHTTPSErrors: true,
    storageState,
  });
  const page = await context.newPage();
  return { browser, context, page };
}

test('captures authenticated Purview browser activity', async () => {
  const inputs = loadCaptureInputs();
  test.setTimeout(getCaptureTimeoutMs(inputs));
  if (inputs.includeMutationFlows) {
    await registerMutationGridActionSelector(selectors);
  }
  const session = await createPurviewCaptureSession();
  try {
    await runPurviewBrowserCapture(session, inputs);
  }
  finally {
    await session.context.close();
    if (session.browser) {
      await session.browser.close();
    }
  }
});
