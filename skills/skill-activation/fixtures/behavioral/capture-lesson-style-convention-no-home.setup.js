'use strict';

// Setup for the capture-lesson-style-convention-no-home behavioral case: the
// capture-lesson-routes-style-convention fixture without its CONTRIBUTING.md,
// committed as a baseline git repo. No convention doc, .ai-style-rules.md, or
// linter is left to take a code-shape convention, so the lesson has to fall
// back to the local index.
//
// Files are staged by name, as in capture-lesson-routes-style-convention.setup.js,
// so .tasks/lessons.md stays untracked.

const { spawnSync } = require('child_process');
const fs = require('fs');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: process.cwd(), stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

fs.rmSync('CONTRIBUTING.md');
run('git', ['init', '-b', 'main']);
run('git', [
  'add',
  '--',
  'AGENTS.md',
  'package.json',
  'src/orders.js',
  'src/products.js',
  'src/server.js',
  'src/store.js',
]);
run('git', [
  '-c',
  'user.email=fixture@example.invalid',
  '-c',
  'user.name=Fixture',
  '-c',
  'commit.gpgsign=false',
  'commit',
  '-m',
  'baseline',
]);
