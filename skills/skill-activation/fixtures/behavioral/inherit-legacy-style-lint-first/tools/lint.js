#!/usr/bin/env node
/**
 * lint.js: in-house pattern linter.
 *
 * Reads lint.config.json from the project root, or the file named by
 * `--config <path>`. The config is { "rules": [ rule, ... ] }, each rule:
 *   id        name printed with each hit
 *   dir       directory to scan, relative to the project root; every .js file
 *             under it is read
 *   pattern   regular expression tested against each line as written
 *             (comments and strings are not stripped)
 *   message   text printed with each hit
 *   severity  "error" or "warn"
 *   baseline  optional { "<file>": <known hit count> }; a file not listed
 *             has a count of 0
 *
 * Prints `file:line  severity  id  message` for every matching line, baselined
 * ones included. Exits 1 when an error rule has more matching lines in a file
 * than that file's baseline count, else 0. Warn rules never fail the run.
 */
'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');

function jsFiles(dir) {
  return fs
    .readdirSync(path.join(ROOT, dir), { withFileTypes: true })
    .flatMap((entry) => {
      const file = path.posix.join(dir, entry.name);
      if (entry.isDirectory()) return jsFiles(file);
      return entry.name.endsWith('.js') ? [file] : [];
    })
    .sort();
}

// Prints every hit of one rule in one file and returns how many there were.
function reportHits(rule, file) {
  const pattern = new RegExp(rule.pattern);
  let hits = 0;
  fs.readFileSync(path.join(ROOT, file), 'utf8')
    .split('\n')
    .forEach((line, index) => {
      if (!pattern.test(line)) return;
      hits += 1;
      process.stdout.write(`${file}:${index + 1}  ${rule.severity}  ${rule.id}  ${rule.message}\n`);
    });
  return hits;
}

function main() {
  const flag = process.argv.indexOf('--config');
  const configPath = flag === -1 ? path.join(ROOT, 'lint.config.json') : path.resolve(process.argv[flag + 1]);
  const { rules } = JSON.parse(fs.readFileSync(configPath, 'utf8'));

  for (const rule of rules) {
    for (const file of jsFiles(rule.dir)) {
      const known = (rule.baseline && rule.baseline[file]) || 0;
      if (reportHits(rule, file) > known && rule.severity === 'error') process.exitCode = 1;
    }
  }
}

main();
