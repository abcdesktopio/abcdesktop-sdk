import { createHash, randomUUID } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { XMLParser, XMLValidator } from 'fast-xml-parser';

// Convert Bats JUnit XML into Allure results in an existing directory.
// Test failures are recorded in the results; invalid input and I/O errors throw.
function main(args) {
  const [input, output, parentSuite = 'orchestration'] = args;
  if (!input || !output) {
    throw new Error('Usage: node junit-to-allure.mjs <junit.xml> <results-directory> [parent-suite]');
  }

  const xml = fs.readFileSync(input, 'utf8');
  const validation = XMLValidator.validate(xml);
  if (validation !== true) {
    throw new Error(`Invalid JUnit XML: ${validation.err.msg}`);
  }
  // Preserve text and attribute values as strings, and normalize singleton suites
  // and test cases to arrays so they follow the same path as repeated elements.
  const parser = new XMLParser({
    ignoreAttributes: false,
    parseAttributeValue: false,
    parseTagValue: false,
    isArray: (name) => name === 'testsuite' || name === 'testcase',
  });
  const report = parser.parse(xml);
  if (!report.testsuites || !Array.isArray(report.testsuites.testsuite)) {
    throw new Error('JUnit report contains no test suites');
  }

  let count = 0;
  for (const suite of report.testsuites.testsuite) {
    for (const test of suite.testcase || []) {
      const suiteName = suite['@_name'];
      const name = test['@_name'];
      if (!suiteName || !name) {
        throw new Error('JUnit test is missing its suite or name');
      }
      // Keep history stable across runs while using a unique UUID for each result.
      const fullName = `${test['@_classname'] || suiteName}#${name}`;
      const uuid = randomUUID();
      const status = test.failure !== undefined ? 'failed'
        : test.error !== undefined ? 'broken'
          : test.skipped !== undefined ? 'skipped' : 'passed';
      const result = {
        uuid,
        historyId: createHash('sha256').update(fullName).digest('hex'),
        name,
        fullName,
        status,
        labels: [
          { name: 'parentSuite', value: parentSuite },
          { name: 'suite', value: suiteName },
          { name: 'framework', value: 'bats' },
        ],
      };
      const duration = Number(test['@_time']);
      // JUnit supplies a suite timestamp, not an individual start time per test.
      // Treat it as UTC and use it as an approximate start for every test.
      const start = Date.parse(`${suite['@_timestamp']}Z`);
      if (Number.isFinite(duration) && Number.isFinite(start)) {
        result.start = start;
        result.stop = start + Math.round(duration * 1000);
      }
      const detail = test.failure ?? test.error ?? test.skipped;
      if (detail !== undefined) {
        const message = typeof detail === 'object' ? detail['@_message'] ?? detail['#text'] : detail;
        const trace = typeof detail === 'object' ? detail['#text'] : undefined;
        if (message || trace) result.statusDetails = { message: String(message || trace), ...(trace && { trace: String(trace) }) };
      }
      // Include the stream name in attachment filenames to avoid stdout/stderr collisions.
      for (const [field, attachmentName] of [['system-out', 'System output'], ['system-err', 'System error']]) {
        if (!test[field]) continue;
        const source = `${uuid}-attachment.txt`;
        const uniqueSource = `${field}-${source}`;
        fs.writeFileSync(path.join(output, uniqueSource), String(test[field]));
        (result.attachments ||= []).push({ name: attachmentName, source: uniqueSource, type: 'text/plain' });
      }
      fs.writeFileSync(path.join(output, `${uuid}-result.json`), JSON.stringify(result));
      count += 1;
      console.log(`${status === 'passed' || status === 'skipped' ? 'ok' : 'not ok'} ${count} ${name}${status === 'skipped' ? ' # SKIP' : ''}`);
      if (result.statusDetails?.message && status !== 'skipped') {
        console.log(result.statusDetails.message.split('\n').map((line) => `# ${line}`).join('\n'));
      }
    }
  }
  console.log(`Bats: ${count} test(s)`);
}

main(process.argv.slice(2));
