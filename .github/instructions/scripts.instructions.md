---
applyTo: "hooks/**/*.js,hooks/**/*.json,skills/**/scripts/*.js,.github/scripts/*.js,scripts/**,**/*.sh,install.sh,install.ps1,install-office-skills.ps1,install-mcp-servers.ps1,.github/workflows/*.yml"
excludeAgent: "cloud-agent"
---

# Script review instructions

Applies to the Node hook, guard, and skill scripts, the bash and PowerShell
installers, hook wiring JSON, and CI workflows. Conventions come from
`.ai-style-rules.md` (Golden Files: `gateguard.js`, `install.sh`,
`lint-pr-body.js`; Naming & State-Control; DONTs), `docs/hooks.md`,
`docs/installers.md`, `docs/models.md`, `docs/style-enforcement.md`,
`README.md`, and `AGENTS.md`.

## JS hooks

- A hook script opens with a JSDoc header (purpose, wire dialects, config env
  vars) and `'use strict'`, defines `main()` last, and calls it only from a
  top-level `try { main() } catch { ...fail open... }`. Every hook fails open
  and never lets an error escape uncaught. `gateguard.js` and `git-guard.js`
  emit an explicit allow decision on failure because Copilot's `PreToolUse`
  is fail-closed; the other hooks simply exit 0.
- Flag a `catch {}` with zero recovery action. A catch either assigns or
  returns a self-evidently safe default (`''`, `null`, `{}`, `[]`), which needs
  no comment, or carries a one-line `/* why */` comment or a
  `process.stderr.write('[Tag] ...')` diagnostic when the fallback changes
  control flow, retries, or picks a non-obvious value. The one exception is a
  catch around a best-effort kill of a child process (the
  `child.kill()`/`process.kill()` fallbacks in the live-run helpers,
  including `skills/skill-comply/scripts/run-codex-cases.js`, `render.js`, and
  `run-smoke-fixtures.js`), which may be empty. Don't flag the existing empty
  catches in the executable probes of `run-activation-cases.js` and
  `run-behavioral-smokes.js` or in `run-behavioral-smokes.js`'s agents-dir
  read, which are known defects.
- Every hook script that reads JSON from stdin uses a `readStdin()` helper that
  returns `''` on any read failure, then `JSON.parse(readStdin() || '{}')` in
  its own try/catch that falls back to `{}` or a safe exit.
  `core-rules-digest.js`'s copy adds an `isTTY` guard and parses in a helper.
- Don't propose factoring duplicated helpers into a shared module. Each hook
  script installs standalone into a harness's scripts directory with no
  shared module root. The intentional copies are `readStdin` (all seven
  hooks), `intEnv` (`delivery-gate.js`, `gateguard.js`, `suggest-compact.js`;
  `scan-context.js` and `run-activation-cases.js` carry their own variants),
  `splitShellSegments` (`hooks/claude/plan-gate.js`,
  `hooks/codex/plan-gate-pilot.js`, and `hooks/git-guard.js`), and
  `detectOutwardMutations` (the two plan-gate files, while `git-guard.js` has
  its own `detectDestructiveGit`).
- `camelCase` for variables and functions, except wire-format fields mirrored
  verbatim from a payload the script didn't design (`tool_name`,
  `tool_input`, `session_id`), which keep their snake_case. A script's own
  JSON report keys are outside this rule.
- `require`s are alphabetical, Node core modules only, no npm dependencies.
  The one exception is `skills/publish-visual-pr/scripts/render.js`, which
  requires `playwright` at call time; don't flag it. Don't flag
  `run-activation-cases.js` and `run-behavioral-smokes.js` listing
  `child_process` last, a known defect.
- Env var flags are `SCREAMING_SNAKE_CASE`, prefixed by the owning script or
  skill (`GATEGUARD_DISABLED`, `DELIVERY_GATE_BLOCK`,
  `COMPACT_CONTEXT_THRESHOLD`), `PT_` for the installers, or a shared family
  prefix when several sibling scripts read the variable
  (`LIVE_CASE_TIMEOUT_MS`). Boolean flags read as the string `"1"`, never
  `true`/`false`, and an unset flag always keeps the safe default: a gate
  stays on at its default posture and a spend stays refused. Don't flag
  `scan-context.js`'s unprefixed `SKILL_LINE_LIMIT`, `RULES_CHAR_LIMIT`, and
  `INSTRUCTIONS_CHAR_LIMIT` or `run-activation-cases.js`'s `DESC_TOKEN_FLOOR`
  and `DESC_CHAR_CEILING`, a known defect.
- A hook that must tell a subagent's tool call from a main-thread one checks
  the same four fields, true if any is a non-empty string: `agent_id`,
  `agentId`, `parent_tool_use_id`, `parentToolUseId`. Flag a hook that
  reimplements this differently or relies on `agent_type` alone, which is
  also set for a whole main-thread session launched with `--agent`. A
  `plan-gate.js` deny inside a subagent adds a line telling it to stop and
  report the missing stamp to its caller; flag a change that drops it.
- Pick the multi-harness mechanism by whether the payload differs. Sniff it at
  runtime when it does (`detectDialect`: `gateguard.js`, `git-guard.js`);
  branch on a static flag baked into the wiring when no payload distinguishes
  the harnesses (`core-rules-digest.js`'s `--copilot`); don't branch when the
  payload is identical (`delivery-gate.js`, Claude and Codex only). Flag
  `detectDialect` added to either of the last two.
- A hook gate marks the gated path checked when it fires, whether it blocks
  or only warns, so each path gates once per session (`gateguard.js`). A hook
  gated on an external unlock (`plan-gate.js`, unlocked by a `plan-and-track`
  Skill invocation) may deny repeatedly, and must say so in its header. A
  guard with no unlock event at all may also deny on every attempt, with no
  once-marker and no stamp to clear, when the fix is to stop using the gated
  action rather than to wait out a session event (plan-gate's todo.md
  shell-write guard). A deny-once guard marks at deny time and treats a
  seconds-old marker as a racing duplicate (`git-guard.js`, plan-gate's
  migration-state and attribution guards). Flag a hook that denies repeatedly
  with no stated rationale.

## CI guard scripts

- `.github/scripts/*.js` guards enforce a convention the instruction files
  state. They share a hook's JSDoc header and `'use strict'`, but
  `'use strict'` comes right after the shebang, and a guard hard-fails loudly
  (nonzero exit) on a real violation instead of failing open. Flag a new
  guard that swallows an error into a soft warning or copies a hook's
  fail-open `try { main() } catch { ...; process.exit(0) }` shape.
- `lint-pr-body.js`'s numbered HARD/WARN header and its dedicated
  `pr-body-lint.yml` workflow are its own convention, not required of every
  guard. `check-digest-preview.js` and `check-doc-links.js` describe their
  HARD findings in prose and run in `install.yml`.
- `lint-pr-body.js`'s graded `{ severity, message }` findings are its own
  model too. The simpler guards (`check-digest-preview.js`,
  `check-split-shell-segments-parity.js`, `check-doc-links.js`, and
  `run-activation-cases.js`'s `--dry-run` coverage check) instead write one
  `FAIL: <offending item> <problem>` line per problem to stderr and exit 1;
  `check-doc-links.js` and the coverage check append `; fix: <hint>` when the
  remedy is a specific edit (`check-doc-links.js`'s header documents the exact
  shape). Flag a new guard of this kind that prints its failures to stdout or
  omits the offending item from the line.
- Each guard ships a same-directory `run-<name>-fixtures.js`. Flag a new
  guard with no fixture runner.
- Every free fixture runner (hook, guard, or skill) runs in both the bash job
  and the PowerShell job of `.github/workflows/install.yml`; the
  `*_ALLOW_SPEND`-gated live runners never do. Flag a new free fixture
  runner added to only one of the two jobs, and a gated live runner added to
  either.

## Skill maintenance scripts

- Skill scripts live at `skills/<name>/scripts/`, use Node core modules only,
  and are self-contained, since sibling skills share no module root. The one
  npm dependency is `playwright`, required at call time by
  `skills/publish-visual-pr/scripts/render.js`, whose header explains it, so
  don't flag that require; any other npm dependency under
  `skills/**/scripts/` is a violation.
- Don't propose factoring the live-run process-control helpers
  (`liveCaseTimeout`, `terminateChildTree`, `handleParentSignal`,
  `runChildCase`, `LIVE_CASE_TIMEOUT_MS`) into a shared module. They are
  verbatim in the two `skill-activation` runners, with a parallel
  implementation in `skills/skill-comply/scripts/run-codex-cases.js` (`fail()`
  for `die()`, `childProcess.spawn()`, `MAX_CAPTURE_BYTES` at 32 MiB against
  `MAX_OUTPUT_BYTES` at 64 MiB). Don't flag those differences for
  reconciling.

## Workflows

- Flag a `run:` block that interpolates attacker-controlled text (a PR or
  issue title, body, or comment) with `${{ }}`, which is template substitution
  before the shell runs, not a quoted value. Pass the text through `env:`,
  write it to a file with `printf '%s'`, and read the file, as
  `pr-body-lint.yml` does with `PR_BODY`.
- Flag a PR that adds `.github/copilot-instructions.md` to the nightly style
  refresh workflow's diff allowlist. Every file the allowlist admits carries
  `excludeAgent: "cloud-agent"`, and that file carries none; the risk is what
  an unattended session writes inside the section the skill owns, which a
  diff check can't bound.

## Shell scripts

- A bash script starts with `#!/usr/bin/env bash`, a header comment on usage
  and idempotency, and `set -euo pipefail`.
- Gate dependencies before any work: `install.sh` uses `need_node()` and
  `need_jq()`, and its siblings use
  `command -v <tool> >/dev/null 2>&1 || { echo "error: ..." >&2; exit 1; }`.
  A genuinely optional step (`install.sh`'s Copilot model default) warns and
  skips instead of exiting. Keep the `>/dev/null 2>&1` on every `command -v`
  probe, and don't flag POSIX core utilities for a missing gate.
- Env tuning uses `${VAR:-default}` (`PT_KEEP_MODEL`). JSON and TOML settings
  edits go through a `mktemp` scratch file and the symlink-safe
  `write_back`. JSON is built with `jq`, never by string concatenation.
- The `install-office-skills.sh` and `install-mcp-servers.sh` siblings take a
  positional `[install|uninstall]` verb, default to install, and validate it
  against that closed set.
- A script that shells out to a third-party CLI pins its version
  (`SKILLS_CLI="skills@1.5.19"`, with `SKILLS_CLI_MIN_NODE` for its Node
  floor), never `npx <tool>@latest`. The one exception is
  `install-mcp-servers.sh`'s `chrome-devtools-mcp@latest`, which its header
  explains; don't flag it.
- Bash locals and functions are `snake_case` (`need_jq`, `frontmatter_field`,
  `write_back`); top-level constants are `SCREAMING_SNAKE_CASE`, env-derived
  or not (`REPO_DIR`, `NON_COPILOT_SKILLS`, `SKILLS_CLI`).

## Hook wiring files (JSON)

- `hooks/claude/*.json`, `hooks/codex/*.json`, and `hooks/copilot/*.json`
  each speak that harness's own wire dialect (Claude and Codex use a
  PascalCase event key such as `PreToolUse` holding a `matcher` plus
  `hooks[].command`; Copilot uses `version:1`,
  `bash`, and `timeoutSec`). Don't propose normalizing one dialect to match
  another: the differing shape is a harness contract.
- The checked-in wiring files carry no logic, only a plain
  `node "__SCRIPTS__/<name>.js"` command; the installers bake the resolved
  absolute scripts path in at install time. Flag a hook JSON that hardcodes an
  absolute path or a `$HOME` / `%USERPROFILE%` expansion instead of the
  placeholder.

## File placement

- Flag a new top-level `scripts/` directory. Skill scripts live at
  `skills/<name>/scripts/`; hook scripts at `hooks/` (shared) or
  `hooks/<harness>/` (harness-specific, plus the JSON wiring). Don't reject a
  harness-specific script under `hooks/<harness>/` as misplaced because it
  isn't JSON.
- A hook's fixture tests sit one level below the hook:
  `hooks/<harness>/scripts/run-<name>-*.js` with
  `hooks/<harness>/fixtures/<name>/cases.json` for a harness-specific hook,
  or `hooks/scripts/` and `hooks/fixtures/<name>/` for a shared hook. The
  `cases.json` split is for declarative cases (`run-git-guard-fixtures.js`,
  `run-delivery-gate-fixtures.js`); a runner whose cases need imperative
  per-case setup, such as building a scratch git repo, keeps them inline and
  ships no `fixtures/<name>/` directory (`run-gateguard-fixtures.js`, whose
  header explains the variant). Flag a hook fixture runner or cases file placed
  anywhere else under `hooks/`, but don't flag a runner with inline cases and
  no cases file when its header documents the variant.

## Installers and cross-platform portability

- `install.sh` (bash + jq) and `install.ps1` (PowerShell 5.1, jq-free) are
  kept in lockstep, each with a parity note in its header listing the managed
  surface. Flag a PR that changes one installer's managed surface (a skill, a
  hook wiring, a default, the digest) without the mirrored change to the
  other.
- They mirror function for function (`copy_agents`/`Copy-Agents`,
  `frontmatter_field`/`Get-AgentFrontmatterField`,
  `render_codex_agent`/`ConvertTo-CodexAgentToml`,
  `upsert_toml_default`/`Set-TomlDefault`). The PowerShell name uses an
  approved Verb-Noun verb, substituting the nearest one for an unapproved
  bash verb (`upsert` becomes `Set-`, `render` becomes `ConvertTo-`); don't
  flag the casing difference. Two divergences are deliberate and must not be
  reconciled: `install.ps1` factors its double-quote decoder into
  `ConvertTo-DecodedDoubleQuoted` while `install.sh` keeps it inline in awk,
  and `install.sh`'s `render_copilot_agent` assigns `frontmatter_field`'s
  result to a local first because `set -e` doesn't see a failure inside a
  command substitution, where `install.ps1` passes the
  `Get-AgentFrontmatterField` call straight in as `ConvertTo-CopilotTools`'s
  argument.
- Both frontmatter decoders treat single-quoted `''` as a plain global
  replace, decode double-quoted `\"`/`\\` in one left-to-right pass (never
  sequential global replaces), and abort the install on an escape they can't
  render. Flag a decoder that switches to sequential replaces or swallows an
  unhandled escape.
- Each `install.sh` and `install.ps1` block that sets a repo-owned harness
  default is preceded by a comment reading "Repo-owned `<name>`, re-asserted
  on every install", plus "(`PT_KEEP_MODEL=1` keeps an existing per-machine
  choice)" when that opt-out gates it, then the rationale, citing an external
  doc URL when the key name doesn't make the semantics self-evident. A
  setting written through `set_json_path`/`Set-JsonPath` omits the parenthetical
  unless it's passed the keep flag (a 5th arg to `set_json_path`, `-Keep` on
  `Set-JsonPath`), which makes `PT_KEEP_MODEL` gate the write and brings the
  parenthetical back (`modelSettings.opus.effortLevel`). A default appended
  through the idempotent array helper `add_json_array_item`/`Add-JsonArrayItem`
  reads "added on every install" rather than "re-asserted" and takes no
  parenthetical, since it always keeps existing entries (`permissions.deny`'s
  `mcp__claude-code-remote__add_repo`). Flag a new managed default with no such
  comment.
- Instruction files get repo content inside a marker-delimited managed block;
  content outside the markers survives re-installs, and a file without
  markers is left alone. The installer never touches `core-rules.local.md`.
  Flag a change that rewrites outside the markers or touches that file.
- A hook wired as more than one entry (`plan-gate.js`'s two `PreToolUse`
  entries, the Codex pilot's `SessionStart` plus `apply_patch` and Bash
  entries) is checked and repaired one entry at a time (matcher + command),
  not with a coarse whole-file presence check. Flag an add-if-absent check
  that treats the hook as installed once any one entry exists, since that
  skips re-adding a newly introduced entry for someone with an older install.
- The Codex and Copilot agent renderers must match the mapping tables in
  `docs/installers.md` and `docs/models.md`. Codex `sandbox_mode` is
  `workspace-write` when `tools` includes Edit or Write and `read-only`
  otherwise. For Copilot, `tools` map through the closed alias table, with an
  unknown tool warned to stderr and dropped. Flag a renderer change that
  disagrees with those tables.
