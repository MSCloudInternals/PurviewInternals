const { readFileSync } = require('node:fs');
const { isDeepStrictEqual } = require('node:util');
const expected = require('../tests/node/fixtures/dlp-alert-empty.json');

// Only selections observed on the Standard tab, in the order sent by the portal.
const clauses = new Map([
  ['High', 'AlertSeverity any 2'],
  ['Medium', 'AlertSeverity any 1'],
  ['Low', 'AlertSeverity any 0'],
  ['Active', 'AlertStatus any 1'],
  ['Investigating', 'AlertStatus any 2'],
  ['Resolved', 'AlertStatus any 3'],
  ['Dismissed', 'AlertStatus any 4'],
  ['High,Low+Active,Resolved', 'AlertSeverity any 2,0 and AlertStatus any 1,3'],
  ['Medium+Dismissed', 'AlertSeverity any 1 and AlertStatus any 4']
]);

function matchesEmptyObservation(json, selection) {
  try {
    const observation = JSON.parse(json);
    const filter = observation?.query?.Filter;
    if (typeof filter !== 'string') return false;
    const timestamp = /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z/g;
    const dates = filter.match(timestamp);
    if (dates?.length !== 2 || dates[0] >= dates[1]) return false;
    if (dates.some(date => new Date(date).toISOString() !== date)) return false;

    const reference = structuredClone(expected);
    reference.query.Filter = reference.query.Filter.replace(timestamp, () => dates.shift());
    if (selection !== undefined) {
      const clause = clauses.get(selection);
      if (!clause) return false;
      reference.query.Filter = reference.query.Filter.replace('ExcludeSimulationAlerts', clause + ' and ExcludeSimulationAlerts');
    }
    if (!isDeepStrictEqual(observation, reference)) return false;

    // After parsed deep equality confirms every expected key is present,
    // extra key tokens in the original JSON reveal duplicates that JSON.parse
    // collapsed, such as an empty value hiding an earlier error.
    const keyCount = text => text.match(/"(?:[^"\\]|\\.)*"\s*:/g).length;
    return keyCount(json) === keyCount(JSON.stringify(expected));
  } catch {
    return false;
  }
}

if (require.main === module) {
  let matches = false;
  try {
    matches = process.argv.length <= 3 && matchesEmptyObservation(readFileSync(0, 'utf8'), process.argv[2]);
  } catch {
    // Do not echo input or parser diagnostics.
  }
  console.log(matches ? 'Matched DLP alert no-data observation.' : 'Observation did not match.');
  process.exitCode = matches ? 0 : 1;
}

module.exports = { matchesEmptyObservation };
