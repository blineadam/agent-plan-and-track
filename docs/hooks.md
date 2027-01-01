# Hooks reference

What each hook script does, which harnesses it runs on, and the wiring contract behind it.

## Shared script architecture

`hooks/core-rules-digest.js`, `hooks/gateguard.js`, `hooks/git-guard.js`, and
`hooks/delivery-gate.js` are shared Node scripts, not one fork per harness.
Each handles harness differences at the point where they matter:

- `gateguard.js` sniffs the wire dialect at runtime (`detectDialect`) and
  branches between Copilot's shape and the shared Claude/Codex shape. Its
  payload differs by harness.
- `git-guard.js` sniffs the wire dialect at runtime the same way gateguard
  does, with one extra wrinkle on its Copilot leg: it has to parse `toolArgs`
  as a JSON-encoded string rather than an object.
- `core-rules-digest.js` branches on a `--copilot` argv flag baked into its
  wiring at install time. Copilot needs a 10-minute throttle, tracked via a
  `.core-rules-last` stamp file, plus `{"additionalContext": ...}` JSON
  wrapping. This is why the old inline bash+jq throttle in `core-rules.json`
  is gone.
- `delivery-gate.js` needs no branching because Claude and Codex expose the
  same `Stop` payload contract.

The `hooks/<harness>/*.json` files carry no logic, only a plain
`node "<scripts>/<name>.js"` command with the `__SCRIPTS__` path baked in at
install time. Each uses its harness's hook contract:

- Claude and Codex use a PascalCase event key (`PreToolUse`) holding a
  `matcher` plus `hooks[].command`.
- Copilot uses `version:1`, `bash`, and `timeoutSec`.

Those keys come from the wire contracts. Do not normalize one shape to match
the other.

All seven Node hook scripts fail open, wrapped in a top-level
`try { main() } catch { ...; process.exit(0) }`. Only `gateguard.js` and
`git-guard.js` need to emit an explicit allow decision because Copilot's
`PreToolUse` is fail-closed. `core-rules-digest.js`, `delivery-gate.js`,
`suggest-compact.js`, `plan-gate.js`, and `plan-gate-pilot.js` simply exit 0
on failure. A hook that produces no output is already a no-op on every
harness.

## core-rules-digest.js

- Hook event: `UserPromptSubmit` on Claude/Codex, `postToolUse` on Copilot.
  Runs on all 3 harnesses.
- Prints the `core-rules.md` plus `core-rules.local.md` digest so the standing
  rules get re-injected mid-session.
- The `--copilot` flag adds the 10-minute throttle via the `.core-rules-last`
  stamp and the `additionalContext` JSON wrapping described above.
- On Claude/Codex it also reads the payload's `prompt` and, when that prompt is
  question-shaped, appends the answer-shape nudge after the digest, backing the
  "answer the question asked" standing rule at the only event that fires before
  the reply is written, and asking for 120 words or fewer unless the user wants
  detail or an artifact. Question detection ignores `?` inside fenced blocks
  and inline code. Unreadable stdin, a non-JSON payload, or a missing `prompt`
  all fail open to the digest alone, so the Copilot path (no prompt in a
  `postToolUse` payload) is unaffected. Fixtures:
  `hooks/scripts/run-core-rules-digest-fixtures.js`.
- Locates the digest via `../core-rules.md` relative to itself, so it needs no
  runtime home-directory lookup.

## gateguard.js

- Hook event: `PreToolUse`. Runs on all 3 harnesses.
- On the first edit to a file per session, injects a fact demand covering
  callers, blast radius, and schemas.
- Defaults to a non-blocking warning on Claude and Codex, and a blocking deny
  on Copilot because Copilot's `PreToolUse` has no soft-warn channel.

### Configuration

- `GATEGUARD_WARN=1` selects warn behavior. On Copilot, where there is no true
  warn channel, this becomes allow plus a stderr note.
- `GATEGUARD_DENY=1` restores blocking behavior on Claude and Codex.
- If both variables are set, `GATEGUARD_DENY` wins on every harness.
- `GATEGUARD_DISABLED=1` turns the gate off entirely.
- `GATEGUARD_EXEMPT_GLOBS` is a comma-separated list of globs to exempt (for
  example `**/generated/**,*.snap`). `*` matches within a path segment, `**`
  across.
- `GATEGUARD_FULL_DENIALS` sets how many firings per session get the full fact
  block before condensing to one line (default 3).

### Repeat-edit notice

Separate from the fact demand, the hook warns when two or more of the git
user's own last five landed changes on the default branch edited the file being
edited. The warning tells
the model to report that count and any spend so far to the user and ask whether
to continue or stop before its next request for a commit, PR, or spend, and
says that a yes to the single step does not answer that.

The count reads git from the file's directory. The default branch is the first
of `origin/HEAD`, `origin/main`, `origin/master`, `main`, and `master` that
exists, found with one `git for-each-ref`, first parent only. With none of them
the check is silent. It never falls back to `HEAD`, so a topic branch's own
commits cannot count even when `origin/HEAD` is unset. One NUL-delimited
`git log -z --name-only` over the newest 100 commits gives each commit's
mailmapped author and changed paths. The user's own commits are those whose
author name or email equals the configured `user.name` or `user.email`, so a
squash merge stamped with a forge's noreply email still matches on name, and
`.mailmap` covers any other alias. Of the newest five of those, the count is
the ones whose list contains the file's exact repo-relative path. Teammates'
changes neither count nor break the count, and with no identity configured the
check is silent. There is no pathspec, so glob characters in a name
such as `app/[id].tsx` cannot match another file. A merge commit on the first
parent counts its diff against its first parent. Created files never count, and
these paths are exempt at any depth and in any case: tests, fixtures, `docs/`,
`AGENTS`, `CLAUDE`, `README`, and `CHANGELOG` files, `.ai-style-rules.md`,
`.github/instructions/`, `.github/copilot-instructions.md`, and lockfiles.

It fires on every edit of such a file, not only the first, but once per agent,
path, and the user's newest own change: the claim is made in a `-repeat`
sibling of the session state directory, so a long session is warned again only
after the user lands another change, not after a teammate's, and a subagent's notice does not use up the parent's. A subagent gets
the notice alone, with no fact demand.

Git runs under one 3 second deadline per hook run, not per call: each call gets
the time remaining, and once it is spent the remaining paths are skipped. A
missing git binary and a directory that is not a git repository are expected
and allow silently. Any other git failure (a timeout, dubious ownership, a
non-zero exit) also allows, but writes one line to stderr, for example
`[GateGuard] repeat-edit check skipped for <path>: git exited 2: <first line of
git's message>. The notice did not run; check that git works in that
directory.` A spent deadline writes that line once, for the path it stopped on.

It is a warning on every harness, so it cannot verify the user was told. On
Copilot it rides the deny reason of a first edit, and a later edit degrades to
a stderr note like every other warn there. `GATEGUARD_DISABLED` and
`GATEGUARD_EXEMPT_GLOBS` cover it; there is no separate setting. The fixtures
are `hooks/scripts/run-gateguard-fixtures.js`.

### Why warn by default on Claude and Codex

The hook used to deny the first edit and mark the file "checked" at the
moment of denial, so the retry that followed always passed; the gate had no
way to confirm the demanded facts were actually presented, only to observe a
second tool call. Two data points, neither of which is a direct
warn-versus-deny comparison:

- Of 1,282 real firings recorded across 167 local sessions, 12 were actually
  classified, spread across 8 projects; none of those 12 showed the demanded
  investigation changing the resulting edit. The remaining firings were never
  classified, so this is a small spot-check, not a full-corpus finding.
- A controlled A/B (4 runs per arm, one fixture, Sonnet) compared blocking
  gateguard against gateguard turned off entirely, not warn against deny.
  The blocking loop cost about 20% more turns and 18% more dollars than the
  off arm, and still produced an identical edit in 4 of 4 runs per arm.

Ceiling caveat: the control arm (hook off) never failed either, so the A/B
measures the blocking loop's cost on a task it could pass without the hook,
and shows no benefit there; it cannot rule out a benefit on a task hard
enough for the control arm to fail. It never measured warn mode at all, so it
doesn't show warn matches deny's accuracy, only that deny's extra cost wasn't
earned back on this one task. One task, one model, not a general verdict on
fact-forcing. Copilot keeps deny by default for the reason given under
gateguard.js above.

## git-guard.js

- Hook event: `PreToolUse`. Runs on all 3 harnesses.
- Gates a closed, named set of destructive git command forms, matched against
  the actual command text rather than gating Bash generally.
- Denies the first occurrence of a blocked kind per session, quoting the
  standing protect-the-working-tree rule; a retry of the same kind then
  passes.

### Why deny-once rather than hard deny or warn

The hook cannot observe whether the user actually asked for the operation, so
it cannot tell a deliberate destructive command from an accidental one.
Hard-denying forever would block a legitimate, intentional use with no way
through. Warning would let an accidental destructive command straight
through. Deny-once forces one conscious re-assertion instead: the same
epistemic position, and the same fix, that `plan-gate.js`'s attribution guard
already uses for its own unverifiable claim.

### stage-env-file is a disclosure tripwire, not a backstop

Four of the five blocked kinds are strictly destructive. `stage-env-file` is
different: it is a disclosure tripwire on an explicitly-named `.env`-pattern
path, not a backstop. `git add .` and `git add -A` are unclosable from
argv, the common accident vector, since the hook sees only the tokens typed,
not what the sweep would actually stage; `.gitignore` plus the standing
never-commit-secrets rule text remain the primary protection, and this hook
is a second check on the narrower explicit-path case, not a substitute for
either. Do not over-trust it as a complete backstop.

### Blocked set

- `reset-hard`: `git reset --hard`.
- `clean-force`: `git clean` with a force flag: `-f`, `--force`, or `-f`
  inside a combined short cluster (`-fd`, `-fdx`, `-xdf`), excluding
  `-n`/`--dry-run` (including `-n` inside a combined short cluster like
  `-fdn`).
- `force-push`: `git push` with `--force`, `-f`, `--force-with-lease`,
  `--force-if-includes`, or `--mirror` (bare, `=value` form, or `-f` inside a
  combined short cluster like `-uf`), or a leading `+` on a refspec argument
  (`git push origin +main`). `--mirror` force-updates every remote ref and
  propagates deletions, a forced rewrite of remote history.
- `discard-worktree`: `git checkout .`, `git checkout -- <path>`,
  `git checkout -f`/`--force` (bare or with a branch), `git switch -f` /
  `--discard-changes`, and `git restore <path>` unless `--staged`/`-S` is
  present without `--worktree`/`-W` (a staged-only restore unstages but never
  touches the worktree).
- `stage-env-file`: `git add` naming a `.env`-pattern file by basename: `.env`
  exactly, or `.env.<suffix>` for any suffix except the conventionally-
  committed template variants (`example`, `sample`, `template`, `dist`,
  `default`, `defaults`), backing the standing never-commit-secrets rule with
  a mechanical check. Also matches a basename that starts with `.env`
  (case-insensitive) and contains a glob metacharacter (`*`, `?`, `[`), such
  as `.env*` or `.env.*`, without evaluating the glob: git accepts a quoted
  fileglob and expands it itself, so `git add '.env*'` can genuinely stage a
  real `.env`. This deliberately over-matches a template glob like
  `.env.example*` too, since the hook cannot know what the glob would
  actually expand to and an extra deny costs one confirmation. Scoped to
  `add` only, not `commit`: see the hook's own STAGE-ENV-FILE IS A
  DISCLOSURE TRIPWIRE header note in `git-guard.js`, and the
  `git commit <pathspec>` entry under Deliberate exclusions below.

`--help`/`-h` on any of the above suppresses the match for that git
invocation. The `git` executable token itself is matched case-insensitively
with an optional `.exe` suffix (`Git`, `GIT`, `git.exe` all match), since this
hook also gates Copilot's `powershell` tool, where those spellings are valid.

### Deliberate exclusions

- Plain `git push`: not destructive, and `yeet` needs it.
- `git push --delete`: removes a named ref rather than rewriting history, so
  it sits outside the closed set this hook's standing rule enumerates.
- `git stash`, `stash pop`, `stash drop`, and `stash clear`: the standing rule
  scopes these by "over work you don't own," which no hook can observe;
  approximating it would risk blocking a session's own stash.
- `git rebase` and `commit --amend`: destructive only against shared history,
  which is also unobservable from the command text, and routine locally.
- `git branch -D`: in upstream's blocked list but not in our rule, and
  reflog-recoverable.
- `git commit <pathspec>` naming a `.env`-pattern file with no prior `git add`
  of that file this session: `stage-env-file` is scoped to `add` only, so a
  bare `commit` naming a path directly is an accepted false negative,
  alongside the `git add .` / `-A` bare-sweep gap below.
- `git restore --staged <path>` (unstages only, worktree untouched) and a
  bare `git checkout <branchname>` / `git checkout -b <name>` (branch
  checkout, not a worktree discard; branch-vs-path ambiguity from the command
  text alone makes this an accepted false negative).
- Indirection such as `bash -c`, `/usr/bin/git`, `env git`, aliases, and
  command substitution: accepted false negatives, matching `plan-gate.js`'s
  documented conservative posture.
- Quote-wrapped flags (`git reset '--hard'`): the tokenizer keeps the quote
  characters as part of the token, so a quoted flag never equals the bare
  token the classifier matches on. `stage-env-file`'s own `add` branch reads
  its pathspecs with a real quote-aware word splitter (`shellWords`) instead,
  which strips quote characters wherever they appear in a word (`git add
  .e"nv"`, `git add config/".env"`, `git add ".env"`, `git add '.env'`, and
  `git add "config dir/.env"` all deny), so this exclusion no longer applies
  there; it still applies to every other kind's flag matching.
- Backslash ambiguity in `stage-env-file`'s own `add` branch: a backslash
  outside single quotes means two different things depending on which shell
  produced the command text, bash's escape-the-next-character rule or
  PowerShell's ordinary path-separator rule, and this hook cannot know which
  one from the command text alone (it gates Copilot's `powershell` tool too,
  see the PowerShell-specific-syntax entry below). `shellWords` takes a
  `backslashEscapes` parameter for this, and the `add` branch reads pathspecs
  under BOTH conventions, matching if either yields a `.env`-pattern
  basename: `git add .\env`, `git add config\.env`, and `git add .\.env` all
  deny under at least one parse. This deliberately over-matches rather than
  under-matches, not chased: a bash command staging a file literally named
  `.\env` (an escaped backslash) also denies. For a secrets tripwire this is
  the correct error direction: an extra deny costs one confirmation, a missed
  one puts a credential in history.
- Git pathspec magic in `stage-env-file`'s own `add` branch is stripped
  before the basename check (`git add ':(literal).env'` and
  `git add ':(glob).env'` both deny, the same as `git add .env`), but only
  for the common forms: the long `:(...)pattern` form (the magic list inside
  the parens is skipped, not validated) and the short `:[/!^]...pattern`
  form. This does not implement git's full pathspec grammar: no attribute
  magic (`:(attr:foo)`), no validation of the magic keywords, no handling of
  exotic/uncommon combinations. An unrecognized or malformed magic-looking
  prefix is left as-is and read as ordinary basename text, an accepted gap
  beyond the two common shapes above.
- A glob pathspec that does not itself begin with `.env`, such as
  `git add '*.env'`: it could expand to a real file like `prod.env`, but the
  hook only glob-matches a basename that already starts with `.env` (see
  `stage-env-file` above), since it never evaluates the glob or touches the
  filesystem to find out what it would expand to. `prod.env` itself is also
  outside `isEnvFilePattern`'s scope regardless, since it is not a
  `.env`-prefixed basename at all.
- `git add .` or `git add -A` with no explicit path: the hook sees only argv
  and cannot know what the sweep would actually stage, so it cannot be gated;
  git's own `.gitignore` handling is the real protection there. `git add -f
  .env` IS caught, since the path is explicit.
- An environment-assignment prefix whose value is itself quoted and contains
  a space (`GIT_AUTHOR_NAME="John Doe" git reset --hard`): whitespace token
  splitting breaks the assignment into two tokens before the leading-
  assignment strip runs, so `git` is never seen as the first token.
- The two-token form of an unrecognized git global option
  (`git --git-dir .git reset --hard`, value in a separate token): resolving
  this needs a full global-option table this classifier doesn't carry; the
  self-contained forms (`--git-dir=...`, `--no-pager`, `-C.`) are still
  caught.
- PowerShell-specific syntax: this hook also gates Copilot's `powershell`
  tool but tokenizes every dialect with bash quoting/separator rules, so a
  PowerShell backtick line continuation splits wrong and can let a
  multi-line command escape the gate. The common single-line case is still
  gated correctly.

### Configuration (git-guard.js)

- `GITGUARD_DISABLED=1` turns the gate off entirely.
- `GITGUARD_WARN=1` demotes the gate to warn on Claude and Codex. Copilot has
  no soft-warn channel, so there it degrades to allow plus a stderr note.

### Fail-open guarantee

Like every other Node hook script here, it is wrapped in a top-level
`try { main() } catch { ...; process.exit(0) }`, so any unexpected failure
allows the command through rather than blocking it.

## delivery-gate.js

- Hook event: `Stop`. Claude and Codex only.
- Runs warn-only pre-finish checks backing verify-before-done and
  capture-lesson. It also nudges when recent assistant text pairs an agreement
  opener with self-blame, and when the final message itself carries an em
  dash, an emoji, or a "Let me"/"I'll" opening, backing the writing-voice
  rule. Because a Stop hook fires after the flagged message is already sent,
  that last check only surfaces mid-loop under `DELIVERY_GATE_BLOCK=1`
  (see the hook's own header); in the default warn-only mode it can flag the
  violation but not undo it.

Copilot's `agentStop` exists, but its output contract is block/allow only. The
documented exit-2 stderr warning was observed only in `~/.copilot/logs`, not in
the user-visible output, on headless CLI 1.0.73. The warn-only design does not
port there yet.

## hooks/claude/suggest-compact.js

Claude-only nudge toward `/compact` when the context is getting large.

- Hook event: `PreToolUse`, on all tools. Subagent tool calls are skipped
  (same id fields as `gateguard.js`), since sidechain transcripts misjudge the
  main context.
- One signal, context size: it reads the latest assistant `usage` record from
  the tail of the session transcript and nudges once real context tokens reach
  the threshold, then again after each interval of further growth. There is no
  tool-call-count signal; call count says nothing about how full the context is.
- Defaults are 500000 tokens with a 100000 interval, sized for a 1M window. A
  200k window auto-compacts before reaching them, so it gets no nudge unless
  `COMPACT_CONTEXT_THRESHOLD` is set lower. Context above 200000 tokens proves a
  1M window (a 200k session can never report more), and from there the message
  names the window percentage.
- The nudge is delivered both as a user-visible `systemMessage` (only the user
  can run `/compact`) and as `additionalContext` so the model can checkpoint
  first. It never blocks a tool call and fails open.
- Env: `COMPACT_CONTEXT_THRESHOLD` (`0` disables the nudge) and
  `COMPACT_CONTEXT_INTERVAL`. The former `COMPACT_THRESHOLD` tool-count
  variable is gone and now has no effect.
- Fixtures: `node hooks/claude/scripts/run-suggest-compact-fixtures.js`.

## hooks/claude/plan-gate.js

- Hook event: `PreToolUse`. Claude only. Codex uses its own disk-delta plan
  stamp and Bash gate (`plan-gate-pilot.js`, below). Copilot has no Skill tool
  and a fail-closed `PreToolUse`, so this hook is not installed there.
- Wired through two `PreToolUse` entries that share a command. One matches
  `Skill|Edit|Write|MultiEdit`; the other matches `Bash` for the mutation gate,
  the scope gate's count of files written through Bash, and the todo.md
  shell-write guard.

It implements several independent gates in one file:

### Stamp gate

Denies `Edit`/`Write`/`MultiEdit` to `.tasks/todo.md` until a `plan-and-track`
Skill invocation stamps the session. The Skill tool call writes the stamp.

### Scope gate

Once a session's distinct edited-file count reaches
`PLANGATE_SCOPE_THRESHOLD` (default `3`) without a stamp, every further
`Edit`/`Write`/`MultiEdit` is denied. This catches a prompt that skips planning
and edits source directly without touching `.tasks/todo.md`.

`.tasks/todo.md`, `.tasks/lessons.md`, and `.claude/settings*.json` are exempt
from the file count.

Files written or removed through `Bash` join the same count, so a heredoc
`cat > f` is not a way around it (a 2026-09-04 executor, denied by this gate,
used exactly that). Only literal operands count: redirect targets (`>`, `>>`,
`N>`, attached `>f`, `>&f`, `>|f`), `tee` operands, the files of an in-place
`sed` or `perl` (including macOS `sed -i ''`), the `cp`/`install` destination,
every `mv` operand, `rm`/`unlink`/`truncate` operands, and a string-literal
path passed to a write API (`open(p, 'w')`, `Path(p).write_text`,
`writeFile`, `appendFile`, `File.write`) in an interpreter's own program
text. That text is the `-c`/`-e` argument of a python, node, ruby, or perl
command, or a heredoc body opened on that command's line. A plain
`cat > f <<EOF` body is data, so write examples quoted in it don't count.
Targets resolve against the session cwd and dedupe with the edit tools by
absolute path, so writing one file through both counts it once. A Bash call
that reaches the threshold is denied and records nothing; if it would also
trip the mutation gate, only the scope deny is emitted.

Never counted: read-only commands (`cat`, `grep`, `sed -n`, `git diff`),
`touch`, `mkdir`, fd dups like `2>&1`, anything under `/dev/`, a target
containing `$` or a backtick, and temp scratch (`os.tmpdir()`, `/tmp`,
`/private/tmp`, `/var/tmp`) outside the cwd. A project that itself lives under
a temp directory is still gated, and the edit tools have no temp exemption.

The Bash side is a regex classifier, so it has accepted false negatives: a
script file whose body is not in the command (`python gen.py`, npm scripts,
codegen, formatters), `git apply`/`checkout`/`restore`/`stash`, `patch`,
dynamic paths, command substitution and `eval`, a `cd` before a relative
write (resolved against the session cwd instead), aliases, full-path binaries
other than an interpreter (`/bin/rm`), and a heredoc nested inside another
heredoc's data. It is a backstop for a session that skipped planning, not a
sandbox.

There is no Codex mirror. `plan-gate-pilot.js`'s scope tracker is a
once-per-session nonblocking warning driven by `apply_patch` disk deltas, with
no per-call count for a Bash write to join.

### Mutation gate

On the `Bash` entry (which also carries the shell-write guard below), counts
distinct outward git/gh mutation kinds toward `PLANGATE_MUTATION_THRESHOLD`
(default `2`): `git push`, `gh pr create`, and `gh pr merge`, classified
conservatively with quote awareness.

Once a session would cross that count without a stamp, the Bash call is
denied. This catches a PR-shaped task that never touches enough files to trip
the scope gate.

The stamp, scope, and mutation gates share one deny-until-stamped model. Unlike
gateguard's once-per-file gate, a bare retry never passes. Only the
`plan-and-track` stamp unlocks the session.

There is no subagent carve-out. A subagent's tool call shares its parent's
`session_id`, so the same stamp check covers delegated writes. A deny inside a
subagent (the same four-field subagent test gateguard uses) adds a line telling it to
stop and report the missing stamp to its caller if it has no Skill tool, rather
than only inviting it to invoke one. This is worded that way because a 2026-09-04 executor, denied
without that line, wrote through a Bash heredoc instead of stopping.

### Content lint

Once a session is stamped, writes to `.tasks/todo.md` are content-linted. A new
unchecked `## Plan` step must carry a trailing owner tag, and `(main)` needs a
colon-separated reason. `PLANGATE_LINT_DISABLED=1` turns off this lint, the Review goal-line lint, and the Budget-line lint below.

### Review goal-line lint

A stamped `.tasks/todo.md` write that adds a `Review` heading (H2 or H3) to a
`Batch N` block must carry a `Goal met: yes` or `Goal met: partial: <gap>`
line, with a non-empty gap, between that heading and the end of the batch
block. "Adds" means the same-numbered batch in the on-disk baseline had no
Review, or the batch is new to the file. This backs `plan-and-track`'s
closeout goal check, which measures the end state against the batch's stated
goal before the Review is written.

Like the content lint, it denies until the line is present, with no
once-marker, and `PLANGATE_LINT_DISABLED=1` turns it off. Reviews already on
disk, including ones written before this lint existed, are never linted.
Batch blocks are parsed the same way as the in-flight batch warning below, so
a Review under no `Batch N` heading is not seen. It covers Claude only:
Codex's `plan-gate-pilot.js` has no `.tasks/todo.md` content lint, and Copilot
has no plan gate.

### Budget-line lint

When the on-disk `.tasks/todo.md` carries a `Budget:` line above its first
`Batch N` heading (at line start, optionally as a list item, with text after
the colon, case-sensitive), a stamped write that adds a `Batch N` block new to
the file must put its own `Budget:` line in that block before its Plan heading,
or anywhere in the block if it has no Plan heading. A line in a trailing
section does not count. This backs `plan-and-track`'s step on capping repeated
paid work, which has the line recorded above the batches and repeated under
each new batch's `Goal:` line so batch compression cannot drop it.

It denies until the line is present, with no once-marker, and
`PLANGATE_LINT_DISABLED=1` turns it off. The deny message also offers the form
for a batch that spends nothing, `Budget: $X of $Y, no spend in this batch`.
Only the record above the first batch arms the lint, so a stray `Budget:` note
inside a batch, or a lowercase `budget: none` note, does not. A baseline with
no such record and edits to a batch already on disk are never linted. It covers
Claude only:
Codex's `plan-gate-pilot.js` has no `.tasks/todo.md` content lint, and Copilot
has no plan gate.

### Migration-state deletion guard

A stamped `.tasks/todo.md` write that would delete an existing
`## Migration State` heading is denied once per session, gateguard-style. This
is the durable block that `migration-discipline` keeps in a target project's
todo file. The marker is written at deny time, so an intentional retry passes.

`PLANGATE_LINT_DISABLED` does not cover this guard.

### In-flight batch removal warning

Several sessions can share one `.tasks/todo.md`. A stamped write that removes a
`Batch N` heading (H1 to H3, e.g. `## Batch 41: title`) whose batch was not
closed out in the on-disk baseline gets a non-blocking warning. A batch block
runs from its heading to the next batch heading, the next H1, or end of file.
It counts as closed out only if it has a `Review` heading, at least one checked
step, and no unchecked step. Line-only summaries like `Batch 40: ...` are not headings and are ignored
on both sides.

The warning is an `additionalContext` with no `permissionDecision`, so the
write always proceeds. It names the batch, says why it was flagged (no fully
checked plan, or no Review, so it may be another session's in-flight work), and tells
the writer to re-read the file and put that batch back exactly as it was before
the write, leaving everything else as the file now stands. It fires every time,
with no once-marker.

It runs last: a migration-state, attribution, tag-lint, or goal-line deny in
the same run wins, and a hook run emits at most one JSON. `PLANGATE_LINT_DISABLED` does not
cover it, since it is a data-loss signal like the migration-state guard;
`PLANGATE_DISABLED=1` does. Any error inside the check emits nothing.

What it does not do:

- It cannot see ownership, so it also warns when a session drops its own
  unfinished batch.
- It does not see an edit that changes a foreign batch's content without
  removing its heading.
- It covers Claude only. Codex's `plan-gate-pilot.js` and Copilot do not have
  it.
- It does not see shell rewrites of the file through `Bash` on its own: the
  shell-write guard below denies those commands before they run.

### Todo shell-write guard

The lints above only see `Edit`/`Write`/`MultiEdit`, so a `Bash` call that
rewrites `.tasks/todo.md` would skip all of them. This was a real incident: an
inline `python3` heredoc compressed a batch that still had unchecked steps and
no Review section, which the edit-tool path would have caught. On the `Bash`
entry, a command that writes or removes `.tasks/todo.md` is denied with a
message to make the same change with the Edit or Write tool.

Write signals: a `>`/`>>` redirect or `tee` (including `tee -a`) targeting the
file; `sed -i`, `perl -i`, or `perl -pi` in a command naming it; `truncate`,
`rm`, or `unlink` on it; `mv` with it as the source; `rm` or `mv` of the
`.tasks` directory itself; `mv`, `cp`, or `install` onto it, except
plan-and-track's legacy migration (`mv tasks/todo.md .tasks/todo.md` onto a
missing file, where a `cd` earlier in the command or a missing hook `cwd`
counts as existing); or an inline interpreter
(python, node, ruby, perl, via heredoc, `-c`, or `-e`) whose body names the
file and calls a write API (`open(` with a `w`/`a`/`x`/`+` mode, `.write(`,
`write_text`, `writeFileSync`/`writeFile`/`appendFile`, `File.write`).
Read-only uses pass: `cat`, `grep`, `sed -n`, `head`, `tail`, `wc`, `awk`
without a redirect onto it, `git diff`, an interpreter that only reads, and a
redirect to a different file.

It scans the raw command text rather than `splitShellSegments`, which strips
heredoc bodies, where an inline script keeps its write. Like the stamp gate it
denies on every attempt, stamped or not, with no once-marker: the way out is
switching tools, not a session event. It runs before the mutation gate's early
exit and appends the subagent line like the other denies.

`PLANGATE_DISABLED=1` turns it off and `PLANGATE_WARN=1` demotes it to a
warning. `PLANGATE_LINT_DISABLED` does not cover it, since it would also
unprotect the Migration State guard.

What it does not do:

- It cannot see a path built dynamically (variables, concatenation, or a `cd`
  into `.tasks` followed by a bare `todo.md`), or a script file whose body is
  not in the command. These are accepted gaps.
- It covers Claude only. Codex's `plan-gate-pilot.js` has no `.tasks/todo.md`
  content lints to bypass, and Copilot has no plan gate, so there is nothing
  to mirror there.

### Attribution guard

A separate guard fires once per session when an unchecked `## Plan` step's
`(main: <reason>)` tag reads as a claim about what the user did or asked rather
than a fact about the work. It also marks at deny time.

Deny-once is deliberate because the attribution may be true and the hook
cannot tell. The point is to force one conscious re-assertion, not to block it
outright.

It inspects steps that are new or whose text changed. A wrapped step carries
its owner tag on a continuation line, which a first-line-only newness test
would miss. The older content lint still looks only at new steps.

Unlike the migration-state guard, `PLANGATE_LINT_DISABLED=1` does cover this
one. It is a phrasing tripwire on a common fingerprint, not a data-loss guard.

## hooks/codex/plan-gate-pilot.js

Installed as `~/.codex/scripts/plan-gate.js`, wired for `apply_patch`
`PreToolUse`/`PostToolUse` plus `Bash` `PreToolUse`.

### Scope tracking

It snapshots declared patch paths, then assesses their disk delta after the
tool runs. It emits one nonblocking `systemMessage` after three distinct
unstamped source paths or a deleted `## Migration State` block.

### Attribution guard (Codex)

Before snapshotting, a narrow exact simulation of single-file structured
`apply_patch` Update File hunks denies once when a new or changed unchecked
`## Plan` step's `(main: <reason>)` tag reads as a claim about what the user
did or asked.

The denial timestamp is stored in the existing session-and-cwd scope record
before the denial completes. Concurrent first calls deny, while an aged,
intentional retry passes.

Multi-file patches, ambiguous context, fuzzy-only or unsupported patch syntax,
unreadable state, and path failures all fail open.
`PLANGATE_LINT_DISABLED=1` disables this attribution check.

### Mutation gate (Codex)

The same session state counts allowed mutation kinds from the closed set
`git push`, `gh pr create`, and `gh pr merge`. The second distinct kind is
denied before execution until the session is stamped. Native `apply_patch`
events stamp from their disk delta. At startup or resume, a `SessionStart` hook
records hashes of the unchecked plan items already on disk, ignoring only the
Markdown list prefix on each first line. If a wrapper hides later patch events,
the Bash gate accepts only a valid unchecked item absent from that baseline,
using the same identity, `verify:`, and owner-tag validation as the native path.

Denied kinds are not recorded, so a bare retry is denied again.

### State handling

It rejects symlinked and outside-cwd paths, while accepting relative or
absolute paths whose canonical parent stays inside the cwd. It retains text
only for `.tasks/todo.md`, stores other paths and the SessionStart plan inventory
as hashes, and stops retaining source paths once it warns. Session-and-cwd
scopes are retained so another session cannot prune a live baseline.

Missing or malformed state fails open. Completed transaction state is removed,
and stale transaction state is bounded by pruning.
