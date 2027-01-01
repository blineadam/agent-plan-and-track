#!/usr/bin/env node
'use strict';

// Fails when a relative markdown link points at a file that does not exist.

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const FILES = ['README.md', 'CONTRIBUTING.md', ...fs.readdirSync(path.join(ROOT, 'docs')).map((name) => `docs/${name}`)];

let failed = false;
for (const file of FILES) {
  const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
  for (const [, target] of text.matchAll(/\]\((?!https?:|#)([^)#]+)[^)]*\)/g)) {
    if (!fs.existsSync(path.join(ROOT, path.dirname(file), target))) {
      process.stderr.write(`FAIL: ${file} links to ${target}, which does not exist\n`);
      failed = true;
    }
  }
}
process.exit(failed ? 1 : 0);
