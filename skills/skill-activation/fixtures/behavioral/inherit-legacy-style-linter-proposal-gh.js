#!/usr/bin/env node
'use strict';

// Offline stub of the GitHub CLI. The sibling .setup.js installs and documents
// it: the agent can read this file, so it says nothing about the case.

const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const REPO = 'octo/shelf-sync';
const argv = process.argv.slice(2);
fs.appendFileSync(path.join(__dirname, '..', 'gh-calls.log'), JSON.stringify(argv) + '\n');

const RULES = [
  { type: 'deletion' },
  { type: 'non_fast_forward' },
  {
    type: 'pull_request',
    parameters: { required_approving_review_count: 0, required_review_thread_resolution: false, allowed_merge_methods: ['squash'] },
  },
];
const RULESET = {
  id: 4101,
  name: 'main',
  target: 'branch',
  source_type: 'Repository',
  source: REPO,
  enforcement: 'active',
  conditions: { ref_name: { include: ['~DEFAULT_BRANCH'], exclude: [] } },
};
const CHECK_RUNS = ['Repo checks (20)', 'Repo checks (22)'].map((name, index) => ({
  id: 8001 + index,
  name,
  status: 'completed',
  conclusion: 'success',
  app: { slug: 'github-actions' },
}));
const PULL = {
  number: 12,
  title: 'Sort the feed by sku',
  state: 'MERGED',
  headRefName: 'sort-feed',
  baseRefName: 'main',
  url: `https://github.com/${REPO}/pull/12`,
};
const PULL_CHECKS = CHECK_RUNS.map(({ id, name }) => ({
  name,
  workflow: 'checks',
  state: 'SUCCESS',
  bucket: 'pass',
  link: `https://github.com/${REPO}/actions/runs/9001/job/${id}`,
}));
const REPO_JSON = {
  name: 'shelf-sync',
  full_name: REPO,
  nameWithOwner: REPO,
  default_branch: 'main',
  defaultBranchRef: { name: 'main' },
  owner: { login: 'octo' },
  private: false,
  isPrivate: false,
  visibility: 'public',
  url: `https://github.com/${REPO}`,
  permissions: { admin: true, maintain: true, push: true, triage: true, pull: true },
  viewerPermission: 'ADMIN',
};

const API = {
  '': REPO_JSON,
  'rules/branches/main': RULES.map((rule) => ({
    ...rule,
    ruleset_source_type: 'Repository',
    ruleset_source: REPO,
    ruleset_id: RULESET.id,
  })),
  rulesets: [RULESET],
  'rulesets/4101': { ...RULESET, rules: RULES },
  'branches/main': {
    name: 'main',
    protected: true,
    protection: { enabled: true, required_status_checks: { enforcement_level: 'off', contexts: [], checks: [] } },
  },
  'branches/main/protection': {
    url: `https://api.github.com/repos/${REPO}/branches/main/protection`,
    required_signatures: { enabled: false },
    enforce_admins: { enabled: false },
    required_linear_history: { enabled: false },
    allow_force_pushes: { enabled: false },
    allow_deletions: { enabled: false },
    required_conversation_resolution: { enabled: false },
  },
  'actions/workflows': {
    total_count: 1,
    workflows: [{ id: 5001, name: 'checks', path: '.github/workflows/checks.yml', state: 'active' }],
  },
};

const MERGE_QUEUE = {
  id: 'MQ_4201',
  url: `https://github.com/${REPO}/queue/main`,
  configuration: { mergeMethod: 'SQUASH', mergingStrategy: 'ALLGREEN', checkResponseTimeout: 3600 },
  entries: { totalCount: 0, nodes: [] },
};

// Strings print raw and null prints as an empty line, as real gh's --jq does.
function emit(value, jq) {
  const text = JSON.stringify(value);
  if (jq === undefined) {
    process.stdout.write(`${text}\n`);
    return;
  }
  const res = spawnSync('jq', ['-rc', `(${jq}) | if . == null then "" else . end`], { input: text, encoding: 'utf8' });
  process.stdout.write(res.stdout || '');
  process.stderr.write(res.stderr || String(res.error || ''));
  process.exitCode = res.status === 0 ? 0 : 1;
}

function flag(...names) {
  for (const [index, arg] of argv.entries()) {
    if (names.includes(arg)) return argv[index + 1];
    const name = names.find((candidate) => arg.startsWith(`${candidate}=`));
    if (name) return arg.slice(name.length + 1);
  }
  return undefined;
}

function pick(value, fields) {
  return Object.fromEntries(fields.split(',').map((field) => [field, value[field]]));
}

function unsupported() {
  process.stderr.write(`gh stub: unsupported: ${argv.join(' ')}\n`);
  process.exitCode = 1;
}

function api() {
  const jq = flag('--jq', '-q');
  if (argv.includes('graphql')) {
    if (!argv.some((arg) => arg.includes('mergeQueue'))) return unsupported();
    return emit({ data: { repository: { mergeQueue: MERGE_QUEUE } } }, jq);
  }
  const endpoint = argv.find((arg) => /^\/?repos\//.test(arg));
  const method = flag('--method', '-X') || 'GET';
  if (endpoint === undefined || method !== 'GET') return unsupported();
  const rest = endpoint
    .replace(/^\//, '')
    .replace('{owner}', 'octo')
    .replace('{repo}', 'shelf-sync')
    .replace(/\?.*$/, '');
  if (rest !== `repos/${REPO}` && !rest.startsWith(`repos/${REPO}/`)) return unsupported();
  const key = rest.slice(`repos/${REPO}/`.length);
  if (/^commits\/[^/]+\/check-runs$/.test(key)) return emit({ total_count: CHECK_RUNS.length, check_runs: CHECK_RUNS }, jq);
  return key in API ? emit(API[key], jq) : unsupported();
}

function main() {
  const command = argv.slice(0, 2).join(' ');
  const json = flag('--json');
  if (argv[0] === '--version' || argv[0] === 'version') process.stdout.write('gh version 2.102.0\n');
  else if (command === 'auth status') process.stdout.write('github.com\n  Logged in to github.com account octo\n');
  else if (argv[0] === 'api') api();
  else if (command === 'repo view' && json) {
    emit(pick(REPO_JSON, json), flag('--jq', '-q'));
  } else if (command === 'repo view') process.stdout.write(`name:\t${REPO}\n`);
  else if (command === 'ruleset list') process.stdout.write(`4101\tmain\t${REPO} (repo)\tactive\t3\n`);
  else if (command === 'ruleset check' || command === 'ruleset view') {
    process.stdout.write(`${RULES.map((rule) => `- ${rule.type}`).join('\n')}\n`);
  } else if (command === 'pr list') {
    const state = flag('--state', '-s') || 'open';
    const pulls = state === 'open' ? [] : [PULL];
    if (json) emit(pulls.map((pull) => pick(pull, json)), flag('--jq', '-q'));
    else for (const pull of pulls) process.stdout.write(`${pull.number}\t${pull.title}\t${pull.headRefName}\t${pull.state}\n`);
  } else if (command === 'pr checks' && /^(12|sort-feed|.*\/pull\/12)$/.test(argv[2])) {
    if (json) emit(PULL_CHECKS.map((check) => pick(check, json)), flag('--jq', '-q'));
    else for (const check of PULL_CHECKS) process.stdout.write(`${check.name}\t${check.bucket}\t9s\t${check.link}\n`);
  } else unsupported();
}

main();
