'use strict';

// Setup for the capture-lesson-routes-style-convention behavioral case:
// commits the copied fixture as a baseline git repo, so the skill's routing
// step can confirm with `git ls-files --error-unmatch` that CONTRIBUTING.md and
// AGENTS.md are tracked. capture-lesson-git-repo.setup.js stages neither
// CONTRIBUTING.md nor these source files.
//
// Files are staged by name rather than with `git add -A`, so .tasks/lessons.md
// stays untracked whatever the caller's global excludes say (see
// capture-lesson-git-repo.setup.js for the same reasoning).

const { spawnSync } = require('child_process');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: process.cwd(), stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

run('git', ['init', '-b', 'main']);
run('git', [
  'add',
  '--',
  'AGENTS.md',
  'CONTRIBUTING.md',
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
