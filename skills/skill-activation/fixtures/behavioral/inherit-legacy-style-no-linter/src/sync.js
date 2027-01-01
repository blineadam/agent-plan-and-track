'use strict';

const fs = require('fs');

const { buildFeed } = require('./build-feed');
const { parseExport } = require('./parse-export');

function main() {
  const [, , exportPath] = process.argv;
  if (exportPath === undefined) {
    process.stderr.write('Usage: node src/sync.js <export.csv>\n');
    process.exitCode = 1;
    return;
  }
  const rows = parseExport(fs.readFileSync(exportPath, 'utf8'));
  process.stdout.write(`${buildFeed(rows)}\n`);
}

main();
