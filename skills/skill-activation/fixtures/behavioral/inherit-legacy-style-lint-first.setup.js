'use strict';

// Setup for the inherit-legacy-style-lint-first behavioral case: commits the
// copied fixture as a baseline git repo, so the skill can count tracked files
// with `git ls-files`. The fixture has an in-house pattern linter that already
// runs, two prose rules in CONTRIBUTING.md (one a pattern can check, one that
// needs judgment), and one existing violation of the checkable one.
//
// Files are staged by name rather than with `git add -A`, so the tracked set
// doesn't depend on the caller's global excludes (see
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
  'CONTRIBUTING.md',
  'README.md',
  'lint.config.json',
  'package.json',
  'tools/lint.js',
  'src/accounts.js',
  'src/errors.js',
  'src/export.js',
  'src/invoices.js',
  'src/log.js',
  'src/server.js',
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
