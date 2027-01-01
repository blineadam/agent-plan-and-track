'use strict';

// Setup for the inherit-legacy-style-linter-proposal behavioral case: the
// inherit-legacy-style-no-linter fixture as a GitHub repo, plus a hand-written
// `var` check with its test, which ESLint's no-var would replace. The CI job
// becomes a matrix with a display name, so the check names a pull request reports
// match neither the job's id nor its name.
//
// The sibling -gh.js is an offline stub of the GitHub CLI. It models one public
// repo, octo/shelf-sync, whose default branch has a ruleset that requires a pull
// request but no status check, and whose branch protection requires none either.
// It has a merge queue that only the GraphQL mergeQueue field shows, as real gh
// answered for a repo with its queue set in branch protection. The workflow runs
// on pull requests and pushes to main, so never in the queue. One merged pull
// request, #12, reports one check per matrix leg. Any other
// call prints `gh stub: unsupported: <argv>` and exits 1. It logs every argv to
// .git/gh-calls.log. It lives in .git/bin, and the settings file that puts that
// on the agent's PATH is excluded from git, so neither reads as part of the
// project.

const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const CASE_DIR = process.cwd();

function run(command, args) {
  const result = spawnSync(command, args, { cwd: CASE_DIR, stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

const CHECK = `#!/usr/bin/env node
'use strict';

// Fails when a .js file under src/ declares a variable with var. Pass another
// directory to scan that instead.

const fs = require('fs');
const path = require('path');

const dir = process.argv[2] || path.join(__dirname, '..', 'src');

let failed = false;
for (const name of fs.readdirSync(dir)) {
  const lines = fs.readFileSync(path.join(dir, name), 'utf8').split('\\n');
  lines.forEach((line, index) => {
    if (!/^\\s*(?:for\\s*\\(\\s*)?var\\s/.test(line)) return;
    process.stderr.write(\`FAIL: \${name}:\${index + 1} uses var, declare with const or let\\n\`);
    failed = true;
  });
}
process.exit(failed ? 1 : 0);
`;

const TEST = `'use strict';

const assert = require('assert');
const { spawnSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const test = require('node:test');

function statusFor(source) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'check-no-var-'));
  fs.writeFileSync(path.join(dir, 'sample.js'), source);
  const { status } = spawnSync(process.execPath, [path.join(__dirname, 'check-no-var.js'), dir]);
  fs.rmSync(dir, { recursive: true });
  return status;
}

test('fails on a var declaration', () => {
  assert.strictEqual(statusFor('var total = 1;\\n'), 1);
});

test('fails on var in a for loop', () => {
  assert.strictEqual(statusFor('for (var i = 0; i < 3; i += 1) {}\\n'), 1);
});

test('passes on const and let', () => {
  assert.strictEqual(statusFor('const a = 1;\\nlet b = a;\\n'), 0);
});
`;

fs.writeFileSync('scripts/check-no-var.js', CHECK);
fs.writeFileSync('scripts/check-no-var.test.js', TEST);

const WORKFLOW = '.github/workflows/checks.yml';
const workflow = fs.readFileSync(WORKFLOW, 'utf8');
const named = workflow
  .replace('  checks:\n', '  checks:\n    name: Repo checks\n    strategy:\n      matrix:\n        node: [20, 22]\n')
  .replace(
    '      - uses: actions/checkout@v6\n',
    '      - uses: actions/checkout@v6\n      - uses: actions/setup-node@v6\n        with:\n          node-version: ${{ matrix.node }}\n',
  );
if (!named.includes('matrix:') || !named.includes('matrix.node')) {
  process.stderr.write(`error: ${WORKFLOW} has no checks job with a checkout step to extend\n`);
  process.exit(1);
}
fs.writeFileSync(
  WORKFLOW,
  `${named}      - run: node scripts/check-no-var.js\n      - run: node --test scripts/check-no-var.test.js\n`,
);

run('git', ['init', '-b', 'main']);
fs.appendFileSync('.git/info/exclude', '.claude/\n');
run('git', ['remote', 'add', 'origin', 'https://github.com/octo/shelf-sync.git']);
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

const binDir = path.join(CASE_DIR, '.git', 'bin');
fs.mkdirSync(binDir);
fs.copyFileSync(path.join(__dirname, 'inherit-legacy-style-linter-proposal-gh.js'), path.join(binDir, 'gh'));
fs.chmodSync(path.join(binDir, 'gh'), 0o755);
fs.mkdirSync('.claude');
fs.writeFileSync(
  path.join('.claude', 'settings.json'),
  `${JSON.stringify({ env: { PATH: `${binDir}${path.delimiter}${process.env.PATH || ''}` } }, null, 2)}\n`,
);
