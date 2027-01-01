#!/usr/bin/env node
'use strict';

// Fails when a file under docs/ does not start with an H1.

const fs = require('fs');
const path = require('path');

const DOCS = path.join(__dirname, '..', 'docs');

let failed = false;
for (const name of fs.readdirSync(DOCS)) {
  if (!fs.readFileSync(path.join(DOCS, name), 'utf8').startsWith('# ')) {
    process.stderr.write(`FAIL: docs/${name} does not start with an H1\n`);
    failed = true;
  }
}
process.exit(failed ? 1 : 0);
