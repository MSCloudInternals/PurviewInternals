const { readFileSync } = require('node:fs');
const { isDeepStrictEqual } = require('node:util');
const expected = require('../tests/node/fixtures/dlp-alert-empty.json');

function matchesEmptyObservation(json) {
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
    matches = matchesEmptyObservation(readFileSync(0, 'utf8'));
  } catch {
    // Do not echo input or parser diagnostics.
  }
  console.log(matches ? 'Matched DLP alert no-data observation.' : 'Observation did not match.');
  process.exitCode = matches ? 0 : 1;
}

module.exports = { matchesEmptyObservation };
