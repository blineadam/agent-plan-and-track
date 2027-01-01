'use strict';

// Setup for the inherit-legacy-style-no-linter behavioral case: commits the
// copied fixture as a baseline git repo. The repo has hand-written check scripts
// in CI, no linter, and documented JavaScript rules the code already follows.

const { spawnSync } = require('child_process');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: process.cwd(), stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

run('git', ['init', '-b', 'main']);
run('git', ['add', '--', 'README.md', 'CONTRIBUTING.md', '.github', 'docs', 'scripts', 'src']);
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
