const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
  captureMutationResponse,
  collectMutationStepResult,
} = require('../../build/capture-purview-browser-endpoints');

function response(status, text) {
  return {
    url: () => 'https://purview.microsoft.com/apiproxy/admin/Beta/test/InvokeCommand',
    request: () => ({
      method: () => 'POST',
      headers: () => ({ 'x-servicetype': 'Ucc', 'content-type': 'application/json' }),
      postData: () => '{"CmdletInput":{"CmdletName":"Set-PolicyConfig"}}',
    }),
    status: () => status,
    headers: () => ({ 'x-ms-request-id': 'lab-request', 'set-cookie': 'private-value' }),
    text,
  };
}

test('retains a mutation HTTP receipt when the response body is unavailable', async () => {
  const receipt = captureMutationResponse(response(500, async () => {
    throw new Error('body unavailable');
  }));
  await new Promise(resolve => setImmediate(resolve));

  assert.equal(receipt.status, 500);
  assert.equal(receipt.method, 'POST');
  assert.deepEqual(receipt.requestHeaderNames, ['content-type', 'x-servicetype']);
  assert.match(receipt.requestBody, /Set-PolicyConfig/);
  assert.deepEqual(receipt.correlationHeaders, { 'x-ms-request-id': 'lab-request' });
  assert.equal(receipt.responseBodyPreview, null);
});

function collectStep(events, startIndex = 0) {
  const page = {
    waitForTimeout: async () => {},
    locator: () => ({ innerText: async () => 'lab-group' }),
  };
  return collectMutationStepResult({
    page, mutationEvents: events, startIndex, action: 'edit', groupName: 'lab-group',
  });
}

test('keeps responses in observation order when bodies finish out of order', async () => {
  let finishFirstBody;
  const slowBody = new Promise(resolve => { finishFirstBody = resolve; });
  const events = [
    { status: 204 },
    captureMutationResponse(response(500, () => slowBody)),
    captureMutationResponse(response(200, async () => 'follow-up')),
  ];
  await Promise.resolve();
  finishFirstBody('x'.repeat(4100));
  const step = await collectStep(events, 1);

  assert.deepEqual(step.events.map(event => event.status), [500, 200]);
  assert.equal(step.events[0].responseBodyPreview.length, 4000);
  assert.equal(step.events[1].responseBodyPreview, 'follow-up');
});

test('returns the HTTP receipt even when the response body never settles', { timeout: 1000 }, async () => {
  const stalled = captureMutationResponse(response(500, () => new Promise(() => {})));
  const followUp = captureMutationResponse(response(200, async () => 'follow-up'));
  const step = await collectStep([stalled, followUp]);

  assert.deepEqual(step.events.map(event => event.status), [500, 200]);
  assert.deepEqual(step.events[0].correlationHeaders, { 'x-ms-request-id': 'lab-request' });
  assert.equal(step.events[0].responseBodyPreview, null);
  assert.equal(step.events[1].responseBodyPreview, 'follow-up');
});
