const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { test } = require('node:test');
const { matchesEmptyObservation } = require('../../build/check-dlp-alert-empty');
const fixture = require('./fixtures/dlp-alert-empty.json');

test('CLI accepts the original fixture bytes and rejects malformed JSON without echoing input', () => {
  const cli = require.resolve('../../build/check-dlp-alert-empty');
  const bytes = readFileSync(require.resolve('./fixtures/dlp-alert-empty.json'));
  for (const [input, status, message] of [
    [bytes, 0, 'Matched DLP alert no-data observation.'],
    ['{"synthetic-canary":', 1, 'Observation did not match.']
  ]) {
    const result = spawnSync(process.execPath, [cli], { input, encoding: 'utf8', timeout: 5000 });
    assert.ifError(result.error);
    assert.equal(result.status, status);
    assert.equal(result.stdout, message + '\n');
    assert.equal(result.stderr, '');
  }
});

test('matches the sanitized HTTP 200 observation with a 204 result regardless of key order', () => {
  const { page, ...rest } = fixture;
  assert.equal(matchesEmptyObservation(JSON.stringify({ ...rest, page })), true);
  assert.equal(fixture.httpStatus, 200);
  assert.equal(fixture.body.ResultCode, 204);
  assert.equal(fixture.body.ResultData, null);
  for (const field of ['DataType', 'Database', 'WaterMark', 'Session']) {
    assert.equal(fixture.body[field], '[redacted]');
  }
});

test('rejects missing or additional fields at every level', () => {
  for (const path of [[], ['query'], ['body'], ['body', 'ErrorData']]) {
    const at = obj => path.reduce((value, key) => value[key], obj);
    for (const key of Object.keys(at(fixture))) {
      const changed = structuredClone(fixture);
      delete at(changed)[key];
      assert.equal(matchesEmptyObservation(JSON.stringify(changed)), false, key);
    }
    const extra = structuredClone(fixture);
    at(extra).Unexpected = null;
    assert.equal(matchesEmptyObservation(JSON.stringify(extra)), false);
  }
});

test('rejects changed requests, errors, populated results and other empty shapes', () => {
  for (const [path, value] of [
    ['method', 'POST'], ['path', '/apiproxy/di/find/ProtectionAlert'],
    ['query.Filter', fixture.query.Filter.trim()], ['query.pagesize', '100'],
    ['httpStatus', 204], ['httpStatus', 403], ['body.ResultCode', 200],
    ['body.ResultCode', '204'], ['body.LastPage', false], ['body.LastPage', 'true'],
    ['body.TotalResultCount', 0], ['body.RecordCount', 0],
    ['body.ResultData', []], ['body.ResultData', [{}]], ['body.Session', 'unexpected'],
    ['body.ErrorData.ErrorMessage', 'failed'], ['body.ErrorData.ErrorType', 'error'],
    ['body.ErrorData.ExceptionName', 'exception']
  ]) {
    const changed = structuredClone(fixture);
    const keys = path.split('.');
    const key = keys.pop();
    keys.reduce((obj, part) => obj[part], changed)[key] = value;
    assert.equal(matchesEmptyObservation(JSON.stringify(changed)), false, path);
  }
});

test('rejects malformed JSON and duplicate keys hiding an error', () => {
  const json = JSON.stringify(fixture);
  assert.equal(matchesEmptyObservation('{"broken":'), false);
  assert.equal(matchesEmptyObservation(json.replace('"ErrorMessage":', '"ErrorMessage":"failed","ErrorMessage":')), false);
});

test('only the two ordered, calendar-valid UTC millisecond timestamps may vary', () => {
  const range = (start, end) => matchesEmptyObservation(JSON.stringify(fixture)
    .replace('2026-11-28T19:45:03.076Z', start).replace('2026-12-28T23:59:59.999Z', end));
  const first = '2024-02-29T23:59:59.999Z';
  const last = '2024-03-01T00:00:00.000Z';
  assert.equal(range(first, last), true);
  assert.equal(range(last, first), false);
  assert.equal(range(first, first), false);
  for (const invalid of ['2023-02-29T00:00:00.000Z', '2024-02-29T24:00:00.000Z',
    '2024-02-29T00:00:00Z', '2024-02-29T00:00:00.000+00:00', '2024-00-01T00:00:00.000Z']) {
    assert.equal(range(invalid, last), false, invalid);
  }
  assert.equal(matchesEmptyObservation(JSON.stringify(fixture).replace('eq true', 'eq false')), false);
});

function filteredObservation(clause) {
  const observation = structuredClone(fixture);
  observation.query.Filter = observation.query.Filter.replace('ExcludeSimulationAlerts', clause + ' and ExcludeSimulationAlerts');
  return JSON.stringify(observation);
}

test('matches only the selected Standard filter and preserves the unfiltered default', () => {
  for (const [selection, clause] of [
    ['High', 'AlertSeverity any 2'],
    ['Medium', 'AlertSeverity any 1'],
    ['Low', 'AlertSeverity any 0'],
    ['Active', 'AlertStatus any 1'],
    ['Investigating', 'AlertStatus any 2'],
    ['Resolved', 'AlertStatus any 3'],
    ['Dismissed', 'AlertStatus any 4'],
    ['High,Low+Active,Resolved', 'AlertSeverity any 2,0 and AlertStatus any 1,3'],
    ['Medium+Dismissed', 'AlertSeverity any 1 and AlertStatus any 4']
  ]) {
    const json = filteredObservation(clause).replace('2026-11-28', '2026-11-30');
    assert.equal(matchesEmptyObservation(json, selection), true, selection);
    assert.equal(matchesEmptyObservation(json), false);
    assert.equal(matchesEmptyObservation(JSON.stringify(fixture), selection), false);
    assert.equal(matchesEmptyObservation(json, selection === 'High' ? 'Medium' : 'High'), false);
    assert.equal(matchesEmptyObservation(json.replace('"LastPage":true', '"LastPage":false'), selection), false);
    assert.equal(matchesEmptyObservation(json.replace('"ErrorType":', '"ErrorType":"failure","ErrorType":'), selection), false);
  }
});

test('matches a literal combined Standard filter with independent dates and spacing', () => {
  const observation = structuredClone(fixture);
  observation.query.Filter = " AlertSource eq 'Office 365 Security & Compliance' and AlertCategory any 1 and StartDate eq 2026-12-01T09:00:00.000Z and EndDate eq 2026-12-31T09:00:00.000Z and AlertSeverity any 2,0 and AlertStatus any 1,3 and ExcludeSimulationAlerts eq true ";
  assert.equal(matchesEmptyObservation(JSON.stringify(observation), 'High,Low+Active,Resolved'), true);
});

test('rejects reordered, repeated, misplaced and unobserved clauses', () => {
  const selection = 'High,Low+Active,Resolved';
  const clause = 'AlertSeverity any 2,0 and AlertStatus any 1,3';
  const json = filteredObservation(clause);
  for (const changed of [
    json.replace('2,0', '0,2'), json.replace('1,3', '1,1,3'),
    json.replace(clause, 'AlertStatus any 1,3 and AlertSeverity any 2,0'),
    json.replace(clause + ' and ', '').replace('StartDate', clause + ' and StartDate'),
    json.replace('eq true', 'eq false')
  ]) {
    assert.equal(matchesEmptyObservation(changed, selection), false);
  }
  assert.equal(matchesEmptyObservation(filteredObservation('AlertSeverity any 2 and AlertStatus any 1'), 'High+Active'), false);
});

test('CLI requires one exact selection for a filtered capture and rejects extra arguments', () => {
  const cli = require.resolve('../../build/check-dlp-alert-empty');
  for (const [args, input, status] of [
    [['High'], filteredObservation('AlertSeverity any 2'), 0],
    [['High', 'Active'], filteredObservation('AlertSeverity any 2'), 1],
    [['synthetic-canary'], JSON.stringify(fixture), 1]
  ]) {
    const result = spawnSync(process.execPath, [cli, ...args], { input, encoding: 'utf8', timeout: 5000 });
    assert.ifError(result.error);
    assert.equal(result.status, status);
    assert.doesNotMatch(result.stdout, /synthetic-canary/);
    assert.equal(result.stderr, '');
  }
});
