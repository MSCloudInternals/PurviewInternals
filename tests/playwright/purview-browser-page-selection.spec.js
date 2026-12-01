const fs = require('node:fs');
const { expect, test } = require('playwright/test');
const { runPurviewBrowserCapture } = require('../../build/capture-purview-browser-endpoints');

const portalOrigin = 'https://purview.example.test';
const captureRoute = `${portalOrigin}/capture`;
const helperUrl = 'https://edge-helper.example.test/';

function createSyntheticContext(urls) {
  function createPage(initialUrl) {
    let url = initialUrl;
    return {
      url: () => url,
      isClosed: () => false,
      on() {},
      async goto(target) { url = target; },
      async waitForTimeout() {},
    };
  }

  const pages = urls.map(createPage);
  return {
    pages: () => [...pages],
    async newPage() {
      const page = createPage('about:blank');
      pages.push(page);
      return page;
    },
  };
}

test.beforeEach(({}, testInfo) => {
  const capturePlan = testInfo.outputPath('capture-plan.json');
  const discoveryPlan = testInfo.outputPath('discovery-plan.json');
  fs.mkdirSync(testInfo.outputDir, { recursive: true });
  fs.writeFileSync(capturePlan, JSON.stringify({ PortalHost: 'purview.example.test' }));
  fs.writeFileSync(discoveryPlan, JSON.stringify({ Routes: [{ Route: '/capture', WaitMs: 1 }] }));
  Object.assign(process.env, {
    PURVIEW_CAPTURE_PLAN: capturePlan,
    PURVIEW_DISCOVERY_PLAN: discoveryPlan,
    PURVIEW_CAPTURE_OUTPUT: testInfo.outputPath('capture.json'),
    PURVIEW_CAPTURE_INCLUDE_MUTATIONS: '0',
  });
});

test('uses the sole portal tab even when a helper tab opened first', async () => {
  const context = createSyntheticContext([helperUrl, `${portalOrigin}/restored`]);

  await runPurviewBrowserCapture({ context });

  expect(context.pages().map(page => page.url())).toEqual([helperUrl, captureRoute]);
});

test('creates a tab when no restored tab matches the HTTPS portal origin', async () => {
  const unrelatedUrls = [
    'edge://newtab/',
    'about:blank',
    'http://purview.example.test/',
    'https://purview.example.test.other.test/',
    `blob:${portalOrigin}/synthetic`,
  ];
  const context = createSyntheticContext(unrelatedUrls);

  await runPurviewBrowserCapture({ context });

  expect(context.pages().map(page => page.url())).toEqual([...unrelatedUrls, captureRoute]);
});

test('reports a fixed status before navigating when multiple portal tabs match', async ({}, testInfo) => {
  const portalUrls = [`${portalOrigin}/one`, `${portalOrigin}/two`];
  const context = createSyntheticContext(portalUrls);

  await expect(runPurviewBrowserCapture({ context })).rejects.toThrow(
    /^PURVIEW_CAPTURE_AMBIGUOUS_PORTAL_TABS: Leave at most one Purview portal tab open in the capture profile and retry\.$/
  );
  expect(context.pages().map(page => page.url())).toEqual(portalUrls);
  expect(fs.existsSync(testInfo.outputPath('capture.json'))).toBe(false);
});

test('preserves an explicitly supplied capture page', async () => {
  const context = createSyntheticContext([helperUrl, 'about:blank']);
  const [, page] = context.pages();

  await runPurviewBrowserCapture({ page, context });

  expect(context.pages().map(page => page.url())).toEqual([helperUrl, captureRoute]);
});
