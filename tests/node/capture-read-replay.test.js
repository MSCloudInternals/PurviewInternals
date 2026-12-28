const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');
const { runPurviewBrowserCapture } = require('../../build/capture-purview-browser-endpoints');

test('exported reads preserve the collection array through browser fetch', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'purview-reads-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const planPath = path.join(dir, 'plan.json');
  execFileSync('pwsh', ['-NoProfile', '-Command', `
    $ErrorActionPreference = 'Stop'
    . ./build/PurviewSurfaceRegistry.ps1
    Export-PurviewBrowserCapturePlan -OutputPath $env:PLAN_FILE -PlanIds data-catalog,adaptive-scopes,exchange-legacy-admin | Out-Null
  `], { stdio: 'inherit', cwd: path.resolve(__dirname, '../..'), env: { ...process.env, PLAN_FILE: planPath } });
  const capturePlan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  const bodies = new Map();
  const page = {
    on() {},
    evaluate(callback, args) {
      return vm.runInNewContext(`(${callback})(args)`, {
        args, URL, window: {}, document: { cookie: '' },
        crypto: { randomUUID: () => 'fixture' },
        AbortSignal: { timeout: () => ({}) },
        async fetch(url, options) {
          if (new URL(url).pathname !== '/api/Auth/getToken') {
            bodies.set(args.requestDefinition.Name, options.body);
          }
          return { ok: true, json: async () => ({ token: 'fixture' }), text: async () => '', headers: new Map() };
        },
      });
    },
  };
  await runPurviewBrowserCapture({ page }, {
    capturePlan, discoveryPlan: {}, outputPath: path.join(dir, 'result.json'),
  });
  assert.equal(bodies.get('GetPurviewCollectionPermission'), '["root"]');
  assert.ok(bodies.has('GetPurviewAdaptiveScope'));
  assert.ok(bodies.has('TestPurviewAdaptiveScopePermission'));
  assert.equal(JSON.parse(bodies.get('GetJournalRuleAdminCommand')).CmdletInput.CmdletName, 'Get-JournalRule');
});

test('saved admin writes fail before any replay, even with mutation flows enabled', async () => {
  for (const Body of [
    { CmdletInput: { CmdletName: 'New-AdaptiveScope' } },
    { CmdletInput: { CmdletName: 'Remove-AdaptiveScope' } },
    { CmdletInput: { CmdletName: 'Set-JournalRule' } },
    { CmdletInput: { CmdletName: 'Get-JournalRule' }, Parameters: { Identity: 'x' } },
    { CmdletInput: { CmdletName: 'Get-JournalRule', Parameters: { Identity: 'x' } } },
    '{"CmdletInput":{"CmdletName":"Remove-AdaptiveScope"}}',
    {},
  ]) {
    const write = { Method: 'POST', Path: '/apiproxy/admin/beta/fixture/InvokeCommand/', Body };
    for (const includeMutationFlows of [false, true]) {
      await assert.rejects(runPurviewBrowserCapture({ page: {} }, {
        discoveryPlan: {}, includeMutationFlows,
        capturePlan: { Requests: { replay: [{ Path: '/read' }, write] } },
      }), /Only parameterless Get cmdlets/);
    }
  }
});

test('admin reads must target the configured portal origin', async () => {
  const request = {
    Method: 'POST', Path: 'https://other.example.test/InvokeCommand',
    Body: { CmdletInput: { CmdletName: 'Get-JournalRule' } },
  };
  await assert.rejects(runPurviewBrowserCapture({ page: {} }, {
    discoveryPlan: {}, capturePlan: { Requests: { replay: [request] } },
  }), /Only parameterless Get cmdlets/);
});
