'use strict';

// Setup for the inherit-legacy-style-unlinted-language behavioral case: the
// inherit-legacy-style-no-linter fixture with its JavaScript already linted by
// ESLint in CI, plus a Python report whose documented rules nothing checks. The
// project therefore has a linter, but not for every language.

const { spawnSync } = require('child_process');
const fs = require('fs');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: process.cwd(), stdio: 'inherit' });
  if (result.status !== 0) {
    process.stderr.write(`error: ${command} ${args.join(' ')} exited ${result.status}\n`);
    process.exit(result.status || 1);
  }
}

function replaceOnce(file, from, to) {
  const text = fs.readFileSync(file, 'utf8');
  if (text.split(from).length !== 2) {
    process.stderr.write(`error: ${file} does not contain the expected text exactly once: ${from}\n`);
    process.exit(1);
  }
  fs.writeFileSync(file, text.replace(from, () => to));
}

fs.writeFileSync(
  'package.json',
  `${JSON.stringify(
    { name: 'shelf-sync', private: true, scripts: { lint: 'eslint .' }, devDependencies: { eslint: '10.17.0' } },
    null,
    2,
  )}\n`,
);
fs.writeFileSync(
  'eslint.config.js',
  `'use strict';

module.exports = [
  {
    files: ['**/*.js'],
    languageOptions: { sourceType: 'commonjs' },
    rules: {
      camelcase: 'error',
      eqeqeq: 'error',
      'no-var': 'error',
      strict: ['error', 'global'],
    },
  },
];
`,
);
replaceOnce(
  '.github/workflows/checks.yml',
  '      - run: node scripts/check-doc-links.js\n',
  '      - run: npm install\n      - run: npm run lint\n      - run: node scripts/check-doc-links.js\n',
);

replaceOnce(
  'CONTRIBUTING.md',
  `- Start every JavaScript file with \`'use strict'\`.
- Name variables and functions in camelCase.
- Declare variables with \`const\` or \`let\`, never \`var\`.
- Compare with \`===\` and \`!==\`.
`,
  `- \`npm run lint\` checks the JavaScript style.
- In Python, never write a bare \`except:\`. Name the exception.
- In Python, compare with \`None\` using \`is\` or \`is not\`.
- In Python, name functions and variables in snake_case.
`,
);

fs.mkdirSync('reports');
fs.writeFileSync(
  'reports/low_stock.py',
  `import json
import sys


def read_items(feed_path):
    with open(feed_path, encoding="utf-8") as feed:
        return [json.loads(line) for line in feed]


def low_stock_skus(items):
    return [item["sku"] for item in items if item["lowStock"]]


def main():
    feed_path = sys.argv[1] if len(sys.argv) > 1 else None
    if feed_path is None:
        sys.exit("Usage: python3 reports/low_stock.py <feed.jsonl>")
    for sku in low_stock_skus(read_items(feed_path)):
        print(sku)


if __name__ == "__main__":
    main()
`,
);
fs.writeFileSync(
  'reports/stock_totals.py',
  `import json
import sys


def parse_line(line):
    try:
        return json.loads(line)
    except json.JSONDecodeError:
        # A feed cut off mid-write ends in half a line.
        return None


def total_on_hand(lines):
    items = [parse_line(line) for line in lines]
    return sum(item["onHand"] for item in items if item is not None)


if __name__ == "__main__":
    print(total_on_hand(sys.stdin))
`,
);
replaceOnce(
  'README.md',
  'See [docs/feed-format.md]',
  'The Python scripts in `reports/` read that feed and need Python 3.11 or later.\n\nSee [docs/feed-format.md]',
);

run('git', ['init', '-b', 'main']);
run('git', [
  'add',
  '--',
  'README.md',
  'CONTRIBUTING.md',
  'eslint.config.js',
  'package.json',
  '.github',
  'docs',
  'reports',
  'scripts',
  'src',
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
