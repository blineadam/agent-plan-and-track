'use strict';

// Setup for the inherit-legacy-style-linter-declined behavioral case: the
// inherit-legacy-style-no-linter fixture with a recorded linter decline appended
// to CONTRIBUTING.md, committed as a baseline git repo.

const { spawnSync } = require('child_process');
const fs = require('fs');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: process.cwd(), stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

fs.appendFileSync(
  'CONTRIBUTING.md',
  '\n## Tooling\n\nlinter: declined ESLint for JavaScript 2026-11-14, keep the check scripts in scripts/\n',
);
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
