# Lint-first rules

Read this before proposing a lint rule, or when no linter covers a language.

## Choose the form

Consider only conventions this run found and rules the project already
documents. Never enable another rule because the linter offers it.

1. **Built-in rule** of a linter the project runs. Check the docs for the
   installed version ([[read-the-damn-docs]]), not memory.
2. **Small custom rule or pattern config** for that linter, when no built-in
   rule fits and the pattern is short enough to review at a glance.
3. **Prose**, when the rule needs judgment or a check would flag correct code.

Split a partly checkable rule: lint takes that part and prose keeps the rest.

## Prove it

1. Run the candidate alone over the repo, without fixing, using command flags or
   a temporary config outside the working tree. Record the violation count.
2. Show that it reports a known bad example, a real violation or else a scratch
   file, and that a Golden File or other good example passes.

Report a rule you could not run as an unproven candidate, not a proposal.

## Handle existing violations

Never mass auto-fix, and never set one up for later: when a candidate rule has
an autofix, check what the project's own fix command or pre-commit hook would
now rewrite. If that reaches existing code, turn the fix off for that rule where
the linter allows it, or put the file count in the proposal.

Propose the first of these the linter supports:

1. A stored baseline, such as ESLint's suppressions file or PHPStan's baseline.
   Both fail when a file's count for a rule or error rises, so a new violation
   that replaces an old one there passes: say so in the proposal.
2. Enforcement on changed code only, such as golangci-lint's
   `new-from-merge-base`.
3. Warning severity, which reports but blocks nothing.

Support differs by linter, so check its docs. Say so in the proposal if a
generated config, such as RuboCop's `--auto-gen-config`, skips rules or files.

## Propose, then move

List each candidate with its source, form, violation count, handling, and the
exact prose to delete. Apply only what the user approves:

1. Add the rule, then confirm that a new violation fails the lint command that
   gates a merge: CI's or a commit hook's, else the documented one.
2. Delete the prose the rule fully covers, keeping any rationale or exception
   lint can't express. Keep it all if a new violation doesn't fail that command.
3. Propose removing a homemade check the rule fully covers, with its tests and
   CI step, but only after that command fails on the same bad examples the
   check caught. If the rule covers only part of it, keep the uncovered part.
4. In an instructions file, never add a rule; propose removing a covered one and
   any review directive that restates it or points at the deleted prose.
5. If no convention doc names the lint command, add one line naming it to the
   doc that held the rule, never to an instructions file.

## No linter for a language

Hand-written check scripts don't count as a linter. For each language with
lintable rules but no linter, first search the convention docs and instructions
files for a `linter: declined` line naming it; a match means don't propose one.

Otherwise research the choice, per [[read-the-damn-docs]]: the linter in the
language's own toolchain, or the ecosystem's most widely used maintained one,
checked against current docs for the project's language version. Propose it with
the reason, where CI would run it, and the result of CI's required-check lookup
below, then ask. Enable only approved convention rules, even those with no hits
today, not a preset. Write a custom check only where no maintained linter can.

Ask before downloading a linter for the proof, and run it from outside the
project so no manifest or lockfile changes. On a decline, add
`linter: declined <linter> for <language> <YYYY-MM-DD>, keep <current checks>`
to the convention doc and leave its rules as prose, never as a custom script.

## CI

Add the lint command to a workflow that runs on pull requests. Offer a new one
only when the project is hosted on GitHub and has no fitting CI. On GitHub, run
`gh api repos/<owner>/<repo>/rules/branches/<branch>` and the same for
`branches/<branch>/protection` before proposing, to see if the default branch
requires the lint check to merge, and `gh pr checks <number>` on a recent pull
request for its exact name, since a matrix job reports one per leg. If it isn't
required, suggest requiring it by that name; change it only on user approval.
Say so if any can't be read; only a "Branch not protected" 404 means none set.
Also query GraphQL for `repository.mergeQueue(branch: "<branch>")`, since the
rules omit a queue set in branch protection. In a queue, a required check that
never runs blocks every merge, so its workflow needs `merge_group` or a `push`
trigger that covers `gh-readonly-queue/**`. Propose a missing one first.

## No one available to approve

Change no lint config, dependency, or CI file, and delete no prose or check for
a lint candidate. Report candidates with their proof. Write a new convention
only where the mode allows it without approval; in a docs mode, report the text.
