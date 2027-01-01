'use strict';

const { builtinModules } = require('module');

function onlyRequire(...extra) {
  const names = [...builtinModules, ...extra].join('|').replace(/\//g, '\\u002F');
  const allowed = `Literal[value=/^(node:|\\.\\.?\\u002F|(${names})$)/]`;
  return ['error', {
    selector: `:matches(CallExpression[callee.name="require"] > .arguments, ImportExpression > .source):not(${allowed})`,
    message: 'Use Node core modules only: installed hooks and skills must run with no npm install.',
  }];
}

module.exports = [
  // .claude/ and .tasks/ hold gitignored local files, including other worktrees.
  { ignores: ['.claude/', '.tasks/', '**/fixtures/'] },
  {
    files: ['**/*.js'],
    languageOptions: { sourceType: 'commonjs' },
    rules: {
      camelcase: ['error', { properties: 'never' }],
      'no-empty': 'error',
      'no-restricted-syntax': onlyRequire(),
      // ignoreRestSiblings allows dropping a key by destructuring around it.
      'no-unused-vars': ['error', { ignoreRestSiblings: true }],
      strict: ['error', 'global'],
    },
  },
  {
    // The one script with an npm dependency; its header explains the call-time require.
    files: ['skills/publish-visual-pr/scripts/render.js'],
    rules: { 'no-restricted-syntax': onlyRequire('playwright') },
  },
];
