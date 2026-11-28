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
      postData: () => '{"CmdletInput":{"CmdletName":"Set-PolicyConfig"}}',
    }),
    status: () => status,
    headers: () => ({ 'x-ms-request-id': 'lab-request', 'set-cookie': 'private-value' }),
    text,
  };
}

test('retains a mutation HTTP receipt when the response body is unavailable', async () => {
  const receipt = await captureMutationResponse(response(500, async () => {
    throw new Error('body unavailable');
  }));

  assert.equal(receipt.status, 500);
  assert.equal(receipt.method, 'POST');
  assert.match(receipt.requestBody, /Set-PolicyConfig/);
  assert.deepEqual(receipt.correlationHeaders, { 'x-ms-request-id': 'lab-request' });
  assert.equal(receipt.responseBodyPreview, null);
});

test('waits for step bodies and keeps responses in observation order', async () => {
  let finishFirstBody;
  const slowBody = new Promise(resolve => { finishFirstBody = resolve; });
  const events = [
    Promise.resolve({ status: 204 }),
    captureMutationResponse(response(500, () => slowBody)),
    captureMutationResponse(response(200, async () => 'follow-up')),
  ];
  const page = {
    waitForTimeout: async () => {},
    locator: () => ({ innerText: async () => 'lab-group' }),
  };

  let finished = false;
  const result = collectMutationStepResult({
    page, mutationEvents: events, startIndex: 1, action: 'edit', groupName: 'lab-group',
  }).then(step => {
    finished = true;
    return step;
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(finished, false);
  finishFirstBody('x'.repeat(4100));
  const step = await result;

  assert.deepEqual(step.events.map(event => event.status), [500, 200]);
  assert.equal(step.events[0].responseBodyPreview.length, 4000);
  assert.equal(step.events[1].responseBodyPreview, 'follow-up');
});
