#!/usr/bin/env node
'use strict';

/**
 * Regression coverage for check-doc-links.js. Free and offline: every case
 * writes a small scratch repo tree under os.tmpdir(), spawns the real script
 * against it with the tree as its positional repo-root argument, and inspects
 * the exit code plus distinguishing substrings of stdout/stderr; nothing here
 * calls a model or the network and the real repo files are never touched.
 *
 * Every case starts from the same clean tree (baseFiles()) and overrides or
 * adds files, so each failing case isolates one rule and each passing case
 * isolates one thing the checker must ignore. For each failing case the
 * assertions require the file:line, the offending target, and a "fix:" hint,
 * since the FAIL line is the checker's whole interface.
 */

const assert = require('assert');
const childProcess = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const SCRIPT = path.join(__dirname, 'check-doc-links.js');

function baseFiles() {
  return {
    'README.md': '# Readme\n\nSee [the catalog](docs/skills.md).\n',
    'AGENTS.md': '# Agents\n',
    'docs/skills.md': '# Skills\n\n- **`alpha`** does a thing.\n- **beta** does another.\n',
    'docs/other.md': '# Other\n\nBack to [readme](../README.md).\n',
    'skills/alpha/SKILL.md': '# alpha\n\nPair with [[beta]] and [[helper]].\nRead [references/x.md](references/x.md).\n',
    'skills/alpha/references/x.md': '# x\n\nRead this when x happens.\n',
    'skills/beta/SKILL.md': '# beta\n',
    'agents/helper.md': '# helper\n',
    'rules/core.md': '# core\n',
  };
}

function writeTree(root, files) {
  for (const [rel, content] of Object.entries(files)) {
    const full = path.join(root, ...rel.split('/'));
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  }
}

function runChecker(root) {
  return childProcess.spawnSync(process.execPath, [SCRIPT, root], { encoding: 'utf8' });
}

function assertExitAndSubstrings(result, expectedStatus, stream, substrings) {
  const detail = `\nstdout: ${result.stdout}\nstderr: ${result.stderr}`;
  assert.strictEqual(result.status, expectedStatus, `expected exit ${expectedStatus}, got ${result.status}${detail}`);
  for (const substring of substrings) {
    assert.ok(result[stream].includes(substring), `expected ${stream} to include "${substring}"${detail}`);
  }
}

// Builds the tree with the given overrides and expects a clean pass.
function expectPass(dir, overrides) {
  writeTree(dir, { ...baseFiles(), ...overrides });
  assertExitAndSubstrings(runChecker(dir), 0, 'stdout', ['OK:']);
}

// Builds the tree with the given overrides and expects one FAIL naming the
// file:line, the target, and a fix hint.
function expectFail(dir, overrides, location, target) {
  writeTree(dir, { ...baseFiles(), ...overrides });
  assertExitAndSubstrings(runChecker(dir), 1, 'stderr', ['FAIL:', location, target, 'fix:']);
}

async function passCleanTree(dir) {
  expectPass(dir, {});
}

async function unresolvedWikiLinkFails(dir) {
  expectFail(
    dir,
    { 'skills/beta/SKILL.md': '# beta\n\nsee also\n[[ghost]]\n' },
    'skills/beta/SKILL.md:4',
    '[[ghost]]'
  );
}

async function wikiLinkResolvesToAgent(dir) {
  expectPass(dir, { 'rules/core.md': '# core\n\nAsk [[helper]].\n' });
}

async function missingRelativeLinkFails(dir) {
  expectFail(
    dir,
    { 'docs/other.md': '# Other\n\nline\nSee [gone](missing/page.md) here.\n' },
    'docs/other.md:4',
    'missing/page.md'
  );
}

async function missingImageFails(dir) {
  expectFail(dir, { 'README.md': '# Readme\n![shot](img/shot.png)\n' }, 'README.md:2', 'img/shot.png');
}

async function missingReferenceDefinitionFails(dir) {
  expectFail(dir, { 'README.md': '# Readme\n\n[ref]: docs/nope.md\n' }, 'README.md:3', 'docs/nope.md');
}

async function skillMissingFromCatalogFails(dir) {
  expectFail(
    dir,
    { 'skills/gamma/SKILL.md': '# gamma\n' },
    'skills/gamma/SKILL.md:1',
    'gamma'
  );
}

async function skillNameOnlyInsideLongerTokenFails(dir) {
  // "gamma" appears only as part of "gamma-extended", which is not a token match.
  expectFail(
    dir,
    {
      'skills/gamma/SKILL.md': '# gamma\n',
      'docs/skills.md': '# Skills\n\n- `alpha`, beta, and `gamma-extended`.\n',
    },
    'skills/gamma/SKILL.md:1',
    'gamma'
  );
}

async function missingScopeDirFails(dir) {
  writeTree(dir, baseFiles());
  fs.rmSync(path.join(dir, 'agents'), { recursive: true, force: true });
  assertExitAndSubstrings(runChecker(dir), 1, 'stderr', ['FAIL:', 'agents', 'fix:']);
}

async function wikiLinkInCodeIgnored(dir) {
  expectPass(dir, {
    'skills/beta/SKILL.md': [
      '# beta',
      '',
      'Inline `[[ghost]]` and ``[[ghost2]]`` are examples.',
      '',
      '```bash',
      '[[ ghost3 ]] and [[ghost4]]',
      '```',
      '',
      '~~~~',
      '[[ghost5]]',
      '```',
      '[[ghost6]]',
      '~~~~',
      '',
    ].join('\n'),
  });
}

async function brokenLinkInCodeIgnored(dir) {
  expectPass(dir, {
    'docs/other.md': [
      '# Other',
      '',
      'Inline `[x](nope.md)` is an example.',
      '',
      '```md',
      '[x](also-missing.md)',
      '[ref]: gone.md',
      '```',
      '',
    ].join('\n'),
  });
}

async function urlsAnchorsAndFragmentsIgnored(dir) {
  expectPass(dir, {
    'docs/other.md': [
      '# Other',
      '',
      '[web](https://example.com/a/b) [mail](mailto:a@example.com) [rel](//cdn.example.com/x)',
      '[top](#other) [frag](../README.md#readme) [query](../README.md?plain=1#readme)',
      '[angle](<../README.md> "a title") [titled](../README.md \'t\') [enc](my%20file.md)',
      '[root](/README.md)',
      '',
    ].join('\n'),
    'docs/my file.md': '# spaced\n',
  });
}

async function crlfFilesScanned(dir) {
  expectPass(dir, {
    'docs/other.md': '# Other\r\n\r\n[ok](../README.md)\r\n```\r\n[bad](nope.md)\r\n```\r\n',
  });
  writeTree(dir, { 'docs/other.md': '# Other\r\n\r\n[bad](nope.md)\r\n' });
  assertExitAndSubstrings(runChecker(dir), 1, 'stderr', ['docs/other.md:3', 'nope.md', 'fix:']);
}

async function skillOnlyInFencedCatalogExampleFails(dir) {
  expectFail(
    dir,
    {
      'skills/gamma/SKILL.md': '# gamma\n',
      'docs/skills.md': '# Skills\n\n- **`alpha`** and **beta**.\n\n```md\n- **`gamma`** example entry\n```\n',
    },
    'skills/gamma/SKILL.md:1',
    'gamma'
  );
}

// A link destination may follow "](" after one line break, so a wrapped
// broken link must still fail, reported at the target's own line.
async function wrappedBrokenLinkFails(dir) {
  expectFail(
    dir,
    { 'docs/other.md': '# Other\n\nSee [gone](\nmissing/page.md\n) here.\n' },
    'docs/other.md:4',
    'missing/page.md'
  );
}

// A code span may wrap across lines inside one paragraph; what it holds is
// an example on every line it covers, but a blank line ends it.
async function wrappedCodeSpanIgnored(dir) {
  expectPass(dir, {
    'docs/other.md': '# Other\n\nInline `example\n[x](nope.md) and\n[[ghost]]` stays code.\n',
    'skills/beta/SKILL.md': '# beta\n\nInline `example\n[[ghost]]` stays code.\n',
  });
  writeTree(dir, { 'docs/other.md': '# Other\n\nA lone ` backtick\n\n[x](nope.md)\n' });
  assertExitAndSubstrings(runChecker(dir), 1, 'stderr', ['docs/other.md:5', 'nope.md', 'fix:']);
}

async function parenthesizedTitleBrokenLinkFails(dir) {
  expectFail(
    dir,
    { 'docs/other.md': '# Other\n\nSee [guide](missing.md (Guide)).\n' },
    'docs/other.md:3',
    'missing.md'
  );
}

// A reference definition's destination may follow its label after one line
// break; the failure points at the destination's own line.
async function wrappedReferenceDefinitionFails(dir) {
  expectFail(
    dir,
    { 'docs/other.md': '# Other\n\nSee [guide][ref].\n\n[ref]:\n  missing.md\n' },
    'docs/other.md:6',
    'missing.md'
  );
}

// Backslash escapes in a destination are removed before resolving, and an
// escaped parenthesis does not end the destination.
async function escapedDestinationResolves(dir) {
  expectPass(dir, {
    'docs/other.md': '# Other\n\nSee [guide](guide\\(v2\\).md) and [titled](guide\\(v2\\).md (Guide)).\n',
    'docs/guide(v2).md': '# guide\n',
  });
}

// A backslash-escaped backtick opens no code span, so what follows it is
// prose and still checked; an escaped backslash before a backtick leaves
// that backtick a real opener.
async function escapedBacktickIsProse(dir) {
  expectFail(
    dir,
    { 'skills/beta/SKILL.md': '# beta\n\nText \\`[bad](missing.md) [[ghost]]\\` here.\n' },
    'skills/beta/SKILL.md:3',
    'missing.md'
  );
  expectPass(dir, { 'skills/beta/SKILL.md': '# beta\n\nText \\\\`[bad](missing.md) [[ghost]]` here.\n' });
}

async function starBulletInDocsFails(dir) {
  expectFail(dir, { 'docs/other.md': '# Other\n\n- ok\n  * nested\n' }, 'docs/other.md:4', 'bullet-marker');
}

// Emphasis, a thematic break, a line that opens with inline code, fenced
// quotes, and files outside the doc-prose scope are not bullets this rule
// covers.
async function starOutsideDocBulletsIgnored(dir) {
  expectPass(dir, {
    'docs/other.md': '# Other\n\n*emphasis* and\n**bold** text\n\n* * *\n\n`name` * value\n\n```md\n* quoted template\n```\n',
    'skills/beta/SKILL.md': '# beta\n\n* out of scope\n',
  });
}

async function referenceWithoutH1Fails(dir) {
  expectFail(
    dir,
    { 'skills/alpha/references/x.md': 'Read this when x happens.\n' },
    'skills/alpha/references/x.md:1',
    'H1'
  );
}

async function referenceWithoutLeadLineFails(dir) {
  // A "Read this when" further down is not the lead line.
  expectFail(
    dir,
    { 'skills/alpha/references/x.md': '# x\n\nSome background.\n\nRead this when x happens.\n' },
    'skills/alpha/references/x.md:1',
    'lead line'
  );
}

async function wrappedLeadLineAccepted(dir) {
  expectPass(dir, {
    'skills/alpha/references/x.md': '# x\n\nCovers x. Read this\nbefore doing x.\n',
  });
}

async function longReferenceNeedsContents(dir) {
  const body = (lines) => `# x\n\nRead this when x happens.\n${'line\n'.repeat(lines - 3)}`;
  expectPass(dir, { 'skills/alpha/references/x.md': body(100) });
  expectPass(dir, { 'skills/alpha/references/x.md': `${body(101)}\n## Contents\n\nTopics:\n\n- one\n` });
  // An empty Contents section does not count, even with a list further down.
  expectFail(
    dir,
    { 'skills/alpha/references/x.md': `${body(101)}\n## Contents\n\n## Next\n\n- one\n` },
    'skills/alpha/references/x.md:1',
    '## Contents'
  );
  expectFail(
    dir,
    { 'skills/alpha/references/x.md': body(101) },
    'skills/alpha/references/x.md:1',
    '## Contents'
  );
}

async function bareReferencePointerFails(dir) {
  expectFail(
    dir,
    { 'skills/alpha/SKILL.md': '# alpha\n\nPair with [[beta]].\nRead `references/x.md` when x.\n' },
    'skills/alpha/SKILL.md:4',
    'references/x.md'
  );
}

async function bracketedPointerWithoutLinkFails(dir) {
  expectFail(
    dir,
    { 'skills/alpha/SKILL.md': '# alpha\n\nSee [`references/x.md`] when x.\n' },
    'skills/alpha/SKILL.md:3',
    'references/x.md'
  );
}

async function linkedOrFencedReferencePointerAccepted(dir) {
  expectPass(dir, {
    'skills/alpha/SKILL.md': [
      '# alpha',
      '',
      'Read [`references/x.md`](references/x.md) when x.',
      '[Read [the] `references/x.md` file](references/x.md) when x.',
      '',
      '```md',
      'Read `references/x.md` when x.',
      '```',
      '',
    ].join('\n'),
  });
}

const CASES = [
  ['pass-clean-tree', passCleanTree],
  ['unresolved-wiki-link-fails', unresolvedWikiLinkFails],
  ['wiki-link-resolves-to-agent', wikiLinkResolvesToAgent],
  ['missing-relative-link-fails', missingRelativeLinkFails],
  ['missing-image-fails', missingImageFails],
  ['missing-reference-definition-fails', missingReferenceDefinitionFails],
  ['skill-missing-from-catalog-fails', skillMissingFromCatalogFails],
  ['skill-name-only-inside-longer-token-fails', skillNameOnlyInsideLongerTokenFails],
  ['missing-scope-dir-fails', missingScopeDirFails],
  ['wiki-link-in-code-ignored', wikiLinkInCodeIgnored],
  ['broken-link-in-code-ignored', brokenLinkInCodeIgnored],
  ['urls-anchors-and-fragments-ignored', urlsAnchorsAndFragmentsIgnored],
  ['crlf-files-scanned', crlfFilesScanned],
  ['skill-only-in-fenced-catalog-example-fails', skillOnlyInFencedCatalogExampleFails],
  ['wrapped-broken-link-fails', wrappedBrokenLinkFails],
  ['wrapped-code-span-ignored', wrappedCodeSpanIgnored],
  ['parenthesized-title-broken-link-fails', parenthesizedTitleBrokenLinkFails],
  ['wrapped-reference-definition-fails', wrappedReferenceDefinitionFails],
  ['escaped-destination-resolves', escapedDestinationResolves],
  ['escaped-backtick-is-prose', escapedBacktickIsProse],
  ['star-bullet-in-docs-fails', starBulletInDocsFails],
  ['star-outside-doc-bullets-ignored', starOutsideDocBulletsIgnored],
  ['reference-without-h1-fails', referenceWithoutH1Fails],
  ['reference-without-lead-line-fails', referenceWithoutLeadLineFails],
  ['wrapped-lead-line-accepted', wrappedLeadLineAccepted],
  ['long-reference-needs-contents', longReferenceNeedsContents],
  ['bare-reference-pointer-fails', bareReferencePointerFails],
  ['bracketed-pointer-without-link-fails', bracketedPointerWithoutLinkFails],
  ['linked-or-fenced-reference-pointer-accepted', linkedOrFencedReferencePointerAccepted],
];

async function main() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'check-doc-links-fixtures-'));
  let failures = 0;
  try {
    for (const [id, handler] of CASES) {
      try {
        await handler(path.join(dir, id));
        process.stdout.write(`PASS ${id}\n`);
      } catch (err) {
        process.stdout.write(`FAIL ${id}: ${(err && err.stack) || err}\n`);
        failures += 1;
      }
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
  process.stdout.write(`${CASES.length - failures}/${CASES.length} PASS\n`);
  process.exit(failures ? 1 : 0);
}

main().catch((err) => {
  process.stderr.write(`${err.stack || err}\n`);
  process.exit(1);
});
