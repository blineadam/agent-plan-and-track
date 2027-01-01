# Lint-first rules

Read this before proposing a lint rule, or when the project has no linter.

## Choose the form

Consider only conventions this run found and rules the project already
documents. Never enable another rule because the linter offers it.

1. **Built-in rule** of a linter the project runs. Check the docs for the
   installed version ([[read-the-damn-docs]]), not memory.
2. **Small custom rule or pattern config** for that linter, when no built-in
   rule fits and the pattern is short enough to review at a glance.
3. **Prose**, when the rule needs judgment or the check would flag correct
   code here.

Split a rule that is only partly checkable: lint takes the checkable part and
prose keeps the rest.

## Prove it

1. Run the candidate alone over the repo with no fix option, using
   command-line flags or a temporary config outside the working tree. Record
   the violation count.
2. Show that it reports a known bad example: a real violation, or a scratch
   file when the repo has none. Show that a Golden File or other good example
   passes.

Report a rule you could not run as an unproven candidate, not a proposal.

## Handle existing violations

Never mass auto-fix, and never set one up for later: when a candidate rule has
an autofix, check what the project's own fix command or pre-commit hook would
now rewrite. If that reaches existing code, turn the fix off for that rule where
the linter allows it, or put the file count in the proposal.

Propose the first of these the linter supports:

1. A stored baseline, such as ESLint's suppressions file or PHPStan's baseline.
   Both store a count per file and rule or error, so they fail when the count
   rises, but a new violation that replaces an old one in the same file passes.
   Say so in the proposal.
2. Enforcement on changed code only, such as golangci-lint's
   `new-from-merge-base`.
3. Warning severity, which reports but blocks nothing.

Support differs by linter, so check its docs. A generated config that turns a
rule off, or excludes whole files, as RuboCop's `--auto-gen-config` can, also
lets new violations through there: say so in the proposal.

## Propose, then move

List each candidate with its source, form, violation count, handling, and the
exact prose to delete. Apply only what the user approves:

1. Add the rule, then confirm that a new violation fails the lint command that
   gates a merge: the one CI or a commit hook runs, or the documented one when
   neither exists.
2. Delete the prose the rule fully covers, keeping any rationale or exception
   lint can't express. When a new violation doesn't fail that command, as with
   a rule CI only warns about, the prose stays.
3. In an instructions file, propose removing a covered rule; never add one.
   Include any review directive that restates the rule or points at the
   deleted prose.
4. If no convention doc names the lint command, add one line naming it to the
   doc that held the rule, never to an instructions file.

## No linter in the project

Hand-written check scripts don't count as a linter. Take each language that has
lintable rules in turn. Before proposing a custom check, search the convention
docs and instructions files for a `linter: declined` line naming that language;
a match ends its linter proposal for good, and no other language's.

Otherwise research the choice, per [[read-the-damn-docs]]: the linter in the
language's own toolchain, or the ecosystem's most widely used maintained one,
checked against current docs for the project's language version. Give the reason
and where CI would run it, and ask. Enable only the approved convention rules,
not a recommended preset. A rule with no violations today is cheap to adopt, so
don't skip it. Write a custom check only for a rule no maintained linter covers.

Ask before downloading a linter for the proof, and run it from outside the
project so no manifest or lockfile changes. On a decline, add
`linter: declined <linter> for <language> <YYYY-MM-DD>, keep <current checks>`
to the convention doc and leave the rules it would have covered as prose: a
custom script that re-creates them is a worse linter.

## CI

Add the lint command to an existing workflow that fits. Offer a new GitHub
Actions workflow only when the project is hosted on GitHub and has no fitting
CI. Making the check required is a separate decision for the user.

## No one available to approve

Change no lint config, dependency, or CI file, and delete no prose because of
a lint candidate. Report the candidates with their proof. A new convention is
written down only where the current mode allows that without approval; in a docs
mode, report the proposed text instead.
