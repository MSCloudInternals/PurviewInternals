const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const { getCaptureTimeoutMs, runPurviewBrowserCapture } = require('../../build/capture-purview-browser-endpoints');
const registry = require('../../build/metadata/purview-surface-registry.json');

function captureInputs(planId) {
  const routes = registry.discoveryRoutes.filter(route => !planId || route.planIds.includes(planId));
  const plans = registry.playwrightPlans.filter(plan => !planId || plan.id === planId);
  return {
    discoveryPlan: { Routes: routes.map(route => ({ WaitMs: route.waitMs ?? 3000 })) },
    capturePlan: {
      Requests: {
        replay: plans.flatMap(plan => plan.groups.flatMap(group =>
          group.requests.map(request => ({ TimeoutMs: request.timeoutMs ?? 20000 })))),
      },
    },
  };
}

test('budgets the default capture from all route waits, navigations and replays', () => {
  const inputs = captureInputs();
  const waits = inputs.discoveryPlan.Routes.reduce((sum, route) => sum + route.WaitMs, 0);
  const replayMs = inputs.capturePlan.Requests.replay.reduce((sum, request) => sum + request.TimeoutMs, 0);
  assert.ok(waits > 120000);
  assert.equal(getCaptureTimeoutMs(inputs),
    40000 + waits + 30000 * inputs.discoveryPlan.Routes.length + replayMs);
});

test('budgets only the selected route and its replay requests for a one-route capture', () => {
  const inputs = captureInputs('portal-bootstrap');
  assert.equal(inputs.discoveryPlan.Routes.length, 1);
  assert.equal(getCaptureTimeoutMs(inputs), 128000);
});

test('uses a finite fallback for omitted and invalid replay timeouts', () => {
  const requests = [{}, { TimeoutMs: 0 }, { TimeoutMs: -1 }, { TimeoutMs: '1000' },
    { TimeoutMs: Infinity }, { TimeoutMs: 1.5 }, { TimeoutMs: 2147483648 }];
  assert.equal(getCaptureTimeoutMs({
    discoveryPlan: {},
    capturePlan: { Requests: { replay: requests } },
  }), 40000 + 20000 * requests.length);
});

test('accounts for fallback waits and adds the mutation budget only for opted-in flows', () => {
  const inputs = {
    discoveryPlan: { Routes: [{}] },
    capturePlan: { MutationFlows: [{}] },
  };
  assert.equal(getCaptureTimeoutMs(inputs), 72000);
  assert.equal(getCaptureTimeoutMs({ ...inputs, includeMutationFlows: true }), 672000);
});

test('applies the navigation limit and shares the replay limit across both fetches', async (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'purview-capture-deadline-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const signal = {};
  const fetchCalls = [];
  const page = {
    on() {},
    async goto(url, options) {
      assert.equal(url, 'https://portal.example.test/');
      assert.equal(options.timeout, 30000);
    },
    async waitForTimeout(ms) {
      assert.equal(ms, 2000);
    },
    async evaluate(callback, args) {
      return vm.runInNewContext(`(${callback})(args)`, {
        args,
        URL,
        window: {},
        document: { cookie: '' },
        crypto: { randomUUID: () => 'fixture-id' },
        AbortSignal: { timeout(ms) {
          assert.equal(ms, 1250);
          return signal;
        } },
        async fetch(url, options) {
          fetchCalls.push(url);
          assert.equal(options.signal, signal);
          return { ok: true, json: async () => ({ token: 'fixture-token' }), text: async () => '', headers: new Map() };
        },
      });
    },
  };
  await runPurviewBrowserCapture({ page }, {
    capturePlan: {
      PortalHost: 'portal.example.test',
      Requests: { replay: [{ Path: 'https://service.example.test/items', TimeoutMs: 1250 }] },
    },
    discoveryPlan: { Routes: [{}] },
    outputPath: path.join(root, 'capture.json'),
  });
  assert.equal(new URL(fetchCalls[0]).pathname, '/api/Auth/getToken');
  assert.equal(fetchCalls[1], 'https://service.example.test/items');
  assert.equal(fetchCalls.length, 2);
});

test('aborts a response body that stalls after headers arrive', async (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'purview-capture-deadline-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const outputPath = path.join(root, 'capture.json');
  const page = {
    on() {},
    async evaluate(callback, args) {
      return vm.runInNewContext(`(${callback})(args)`, {
        args,
        URL,
        AbortSignal,
        window: {},
        document: { cookie: '' },
        crypto: { randomUUID: () => 'fixture-id' },
        async fetch(url, { signal }) {
          assert.equal(url, 'https://portal.example.test/stalled');
          return new Response(new ReadableStream({
            start(controller) {
              controller.enqueue(new Uint8Array([65]));
              // Keep the fixture alive for the unref'ed deadline and fail if it never fires.
              const watchdog = setTimeout(() => controller.error(new Error('Stalled body was not aborted')), 2000);
              t.after(() => clearTimeout(watchdog));
              signal.addEventListener('abort', () => controller.error(signal.reason), { once: true });
            },
          }));
        },
      });
    },
  };
  await assert.rejects(runPurviewBrowserCapture({ page }, {
    capturePlan: {
      PortalHost: 'portal.example.test',
      Requests: { replay: [{ Path: '/stalled', TimeoutMs: 25 }] },
    },
    discoveryPlan: {},
    outputPath,
  }), { name: 'TimeoutError' });
  assert.equal(fs.existsSync(outputPath), false);
});
