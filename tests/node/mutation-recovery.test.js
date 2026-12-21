const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { runPurviewBrowserCapture } = require('../../build/capture-purview-browser-endpoints');

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'purview-mutation-recovery-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const outputPath = path.join(root, 'fixture-capture.json');
  return { root, outputPath, receiptPath: outputPath + '.recovery.jsonl' };
}

function mockPage({ onSave = () => {}, failAction = 'Edit' } = {}) {
  let filledGroupName;
  const saves = [];
  const gridCalls = [];
  const dialogHandle = { async dispose() {} };
  const saveControl = {
    async click() {
      onSave(filledGroupName, saves.length);
      saves.push(filledGroupName);
    },
    async elementHandle() { return saveControl; },
    async evaluateHandle() {
      return {
        async evaluate(callback) { return callback({ stop: () => true }); },
        async dispose() {},
      };
    },
    async scrollIntoViewIfNeeded() {},
    async waitForElementState() {},
    async dispose() {},
  };
  const locator = {
    first: () => locator,
    nth: () => locator,
    locator: () => locator,
    getByRole(role, { name }) {
      return role === 'button' && name === 'Save' ? saveControl : locator;
    },
    getByLabel(name) {
      return name === 'Group name' ? {
        async elementHandle() { return this; },
        async fill(value) { filledGroupName = value; },
        async inputValue() { return filledGroupName; },
        async evaluate() { return true; },
        async dispose() {},
      } : locator;
    },
    async elementHandle() { return dialogHandle; },
    async fill() {},
    async check() {},
    async click() {},
    async innerText() { return 'unrelated synthetic page text'; },
  };
  return {
    saves,
    gridCalls,
    page: {
      async goto(url) { assert.equal(new URL(url).hostname, 'portal.example.test'); },
      async waitForTimeout() {},
      async evaluate() {},
      on() {},
      getByRole: () => locator,
      locator(selector) {
        if (!selector.startsWith('purview_mutation_action=')) {
          return locator;
        }
        const { actionTitle } = JSON.parse(decodeURIComponent(selector.split('=')[1]));
        return {
          async elementHandle() {
            const guard = { arm() {}, stop: () => true };
            return {
              async evaluateHandle() {
                return { async evaluate(callback) { return callback(guard); }, async dispose() {} };
              },
              async scrollIntoViewIfNeeded() {},
              async click() {
                gridCalls.push(actionTitle);
                if (actionTitle === failAction) {
                  throw new Error(`Fixture ${actionTitle} failure`);
                }
              },
              async dispose() {},
            };
          },
        };
      },
    },
  };
}

function runCapture(page, outputPath, flowType, includeMutationFlows = true) {
  return runPurviewBrowserCapture({ page }, {
    capturePlan: {
      PortalHost: 'portal.example.test',
      MutationFlows: [{
        flowType,
        groupNamePrefix: 'Synthetic recovery fixture',
        sectionLabel: `Fixture ${flowType}`,
      }],
    },
    discoveryPlan: {},
    outputPath,
    includeMutationFlows,
  });
}

function readReceipts(receiptPath) {
  return fs.readFileSync(receiptPath, 'utf8').trimEnd().split('\n').map(line => JSON.parse(line));
}

test('durably records only the exact name and section before each create save, including on failure', async (t) => {
  const { root, outputPath, receiptPath } = fixture(t);
  const expected = [];

  for (const flowType of ['FileExtensionGroup', 'PrinterGroup', 'RemovableMediaGroup']) {
    const failAction = flowType === 'RemovableMediaGroup' ? 'Delete' : 'Edit';
    const { page, saves, gridCalls } = mockPage({
      failAction,
      onSave(groupName, priorSaves) {
        assert.match(groupName, /^Synthetic recovery fixture \d+$/);
        if (priorSaves === 0) {
          expected.push({ groupName, sectionLabel: `Fixture ${flowType}` });
        }
        assert.deepEqual(readReceipts(receiptPath), expected);
      },
    });
    await assert.rejects(runCapture(page, outputPath, flowType), new RegExp(`Fixture ${failAction} failure`));
    assert.deepEqual(readReceipts(receiptPath), expected);
    assert.deepEqual(fs.readdirSync(root), [path.basename(receiptPath)]);
    assert.equal(saves.length, failAction === 'Edit' ? 1 : 2);
    assert.deepEqual(gridCalls, failAction === 'Edit' ? ['Edit'] : ['Edit', 'Delete']);
  }
});

test('preserves an interrupted receipt fragment and appends a separate complete record', async (t) => {
  const { outputPath, receiptPath } = fixture(t);
  const priorLine = JSON.stringify({ groupName: 'Previous fixture', sectionLabel: 'Previous section' });
  const fragment = '{"groupName":"Interrupted';
  fs.writeFileSync(receiptPath, priorLine + '\n' + fragment);
  const { page, saves } = mockPage({
    onSave(groupName) {
      const records = fs.readFileSync(receiptPath, 'utf8').split('\n');
      assert.deepEqual(records, [
        priorLine,
        fragment,
        JSON.stringify({ groupName, sectionLabel: 'Fixture FileExtensionGroup' }),
        '',
      ]);
    },
  });

  await assert.rejects(runCapture(page, outputPath, 'FileExtensionGroup'), /Fixture Edit failure/);
  assert.equal(saves.length, 1);
});

test('does not submit create or attempt recovery when the receipt cannot be written', async (t) => {
  const { root, outputPath, receiptPath } = fixture(t);
  fs.mkdirSync(receiptPath);
  const { page, saves, gridCalls } = mockPage();
  await assert.rejects(runCapture(page, outputPath, 'FileExtensionGroup'), { code: 'EISDIR' });
  assert.deepEqual(saves, []);
  assert.deepEqual(gridCalls, []);
  assert.deepEqual(fs.readdirSync(root), [path.basename(receiptPath)]);
});

test('read-only capture writes its usual output with no recovery receipt', async (t) => {
  const { root, outputPath } = fixture(t);
  const { page, saves, gridCalls } = mockPage();
  await runCapture(page, outputPath, 'FileExtensionGroup', false);
  assert.deepEqual(fs.readdirSync(root), [path.basename(outputPath)]);
  assert.deepEqual(JSON.parse(fs.readFileSync(outputPath, 'utf8')).executedMutations, []);
  assert.deepEqual(saves, []);
  assert.deepEqual(gridCalls, []);
});
