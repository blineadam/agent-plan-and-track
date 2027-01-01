# Managed defaults and subagents

## Managed defaults

The installer sets a model default for each harness (on Copilot and Codex so
routine work does not run at top-tier cost, on Claude Code to run Opus
throughout), plus an output style, an artifact toggle, and an auto-background
limit for Claude Code. These settings are repo-owned: every install restores the
intended default, even on a machine that has drifted. What each default does
depends on the harness:

| Harness | Default | Effect |
| --- | --- | --- |
| Claude Code | `model: opus` | Opus in every mode |
| Claude Code | `modelSettings.opus.effortLevel: medium` | Run Opus at medium effort, its own default and Anthropic's recommended start |
| Claude Code | `modelSettings.opus.autoCompactWindow: 1000000` | Compact Opus at its full 1M window (2.1.334 defaults to about 400K) |
| Claude Code | `switchModelsOnFlag: true` | Switch models on a safety flag instead of stopping |
| Claude Code | `outputStyle: Concise` | Trim narration in responses (needs Claude Code v2.1.237+) |
| Claude Code | `enableArtifact: false` | Drop the Artifact tool, and its always-on schema, from sessions |
| Claude Code | `env.CLAUDE_CODE_AUTO_BACKGROUND_TIMEOUT_MS: "30000"` | Move a shell command still running after 30 seconds to the background |
| Codex | `plan_mode_reasoning_effort: xhigh` | Plan mode: `xhigh`; execution unchanged |
| Copilot | `model: auto` | Let Copilot choose per task; no fixed phase split |

[The installers reference](installers.md#managed-defaults) sources the artifact
toggle against the Claude Code settings documentation and covers what turning
artifacts back on takes.

Install with `PT_KEEP_MODEL=1` to keep a machine's existing Claude and Copilot
model, Opus effort level, Opus auto-compact window, output-style, artifact, and
auto-background settings, including `switchModelsOnFlag`, instead of overwriting
them. The Codex plan-mode effort still updates.

## Tiered subagents

Tiered subagents install to `~/.claude/agents/`. The installer also renders
them into each harness's native format: TOML under `~/.codex/agents/` and
Markdown custom agents under `~/.copilot/agents/`.

Each agent carries a model and effort assignment sized to the work. Routine
delegation stays on a cheaper tier, while judgment calls use a stronger tier
that a same-topic skill cannot guarantee.

- **`architect-reviewer`** (Fable, read-only) weighs a non-trivial design
  decision before it's locked in: coupling, blast radius, simpler
  alternatives. Never implements.
- **`security-auditor`** (Fable, read-only) reviews security-sensitive code
  (auth, injection, secrets) and reports exploit scenarios ranked by
  severity. Never patches.
- **`fable-advisor`** (Fable, read-only) gives an independent gut-check on a
  decision at a commitment boundary, in under 300 words. Never implements.
- **`planner`** (Opus, read-only) turns a non-trivial task into an ordered
  implementation spec naming exact files, steps, and verification. Never
  implements.
- **`researcher`** (Sonnet, read-only) offloads exploration: mapping code,
  finding callers, gathering the facts an edit needs. Never writes.
- **`debugger`** (Sonnet, read-only + Bash) reproduces a failure and traces
  it to root cause before any fix is attempted, then hands back a failing
  regression test. Never edits code.
- **`executor`** (Sonnet) carries out an already-written spec, the shape
  `planner` produces: exact files, ordered steps, per-step verification.
  Stops and reports on any spec gap instead of improvising.
- **`mechanic`** (Haiku) handles already-decided mechanical edits, and
  kicks anything needing a judgment call back to you.

The `executor` and `researcher` assignments were measured on 2026-10-13
against cheaper settings, run in the
[egress sandbox](../skills/skill-activation/references/live-run-egress-proxy.md):

| Agent | Current | Cheaper setting tried | Result | Saving |
| --- | --- | --- | --- | --- |
| `executor` | Sonnet, high | Sonnet, medium | Same hidden-test pass rate (100%), slightly more scope creep | About $0.01 per run |
| `researcher` | Sonnet, high | Sonnet medium; Haiku high; Haiku medium | Sonnet medium scored 0.94 vs 0.99 on fact keys; errors in 2 of 9 answers on Haiku high, 6 of 9 on Haiku medium, 0 of 9 on Sonnet high (each judged twice) | About 15% on Sonnet medium, 90% on Haiku |

Each setting ran three times per task, on tasks drawn from this repo, and a
single blinded reviewer scored the Haiku outputs, so treat this as the bar a
change has to beat, not settled proof. To re-measure with
`claude -p --agent`, pass `--effort` explicitly: on Claude Code 2.1.296 that
mode ignored the agent's frontmatter effort, though a real subagent dispatch
honored it.

`planner` moved from xhigh to high on 2026-12-27, after a rerun on Opus 5.6 in
the same sandbox: five plans per setting over three tasks from this repo, each
scored by two blinded reviewers.

| Effort | Mean score (of 10) | Rubric coverage | Cost per plan | Time per plan |
| --- | --- | --- | --- | --- |
| high | 8.1 | 91% | $1.53 | 142s |
| xhigh | 7.7 | 90% | $1.78 | 194s |

The gap is too small for this sample to show that high plans better, only that
xhigh showed no gain. It reverses the 2026-10-13 result, taken before Opus 5.6,
where one blinded reviewer scored high's plans 7.0 and xhigh's 8.7. Codex
renders the same effort for its planner, which was not measured.

### Harness mappings and fallbacks

If your account doesn't have Fable access, agents pinned to it just fall
back to your normal model. Codex gets the same eight agents through the
current compatibility mapping:

| Source tier | Codex model |
| --- | --- |
| Fable | `gpt-6-astra` |
| Opus | `gpt-5.6-sol` |
| Sonnet | `gpt-5.6-terra` |
| Haiku | `gpt-5.6-luna` |

All four slugs come from [OpenAI's Codex models
page](https://developers.openai.com/codex/models), which notes that
`gpt-6-astra` availability depends on the rollout, your sign-in method, and
your client. The rendered TOML pins each slug literally, and neither that page
nor the subagent reference below documents what Codex does when an account
cannot use a pinned model, so that outcome is unverified. If an agent fails to
run on `gpt-6-astra`, change the `fable` line of the mapping and reinstall.
The rendered Codex profile carries the assigned reasoning effort and sandbox
mode. Copilot also gets the same eight agents, but only
tool permissions carry over there, not the model tier or effort.

### Invoking agents

Claude picks an agent automatically, or you can call one by name: "use the
researcher agent to..."

Copilot CLI uses its custom-agent and subagent-delegation system. Invoke an
installed agent through `copilot --agent=<name>`, the `/agent` picker, or by
naming the agent in a prompt. The native files live at
`~/.copilot/agents/*.agent.md`.

Current Codex releases delegate after a direct request or applicable
`AGENTS.md` and skill instructions; `/agent` shows the threads in an
interactive CLI session.
[OpenAI's subagent reference](https://developers.openai.com/codex/subagents)
documents that a custom agent's `model` and `model_reasoning_effort` take
precedence when set. Its effective sandbox can still be narrower than the
rendered mode because subagents inherit the parent runtime policy.

Codex CLI 0.147.0 note: the tagged
[spawn handler](https://github.com/openai/codex/blob/rust-v0.147.0/codex-rs/core/src/tools/handlers/multi_agents_v2/spawn.rs#L210-L235)
defaults an omitted `fork_turns` to full history, and its
[shared validation](https://github.com/openai/codex/blob/rust-v0.147.0/codex-rs/core/src/tools/handlers/multi_agents_common.rs#L226-L235)
rejects a named agent override in that mode. Use `none` for a self-contained
handoff or a positive bounded count when prior turns are required.

## Per-tool notes

### Claude

The digest is injected every turn through a `UserPromptSubmit` hook, so edits
to `core-rules.md` take effect immediately. The installer writes the
`attribution` block (empty commit and PR text, `sessionUrl: false`), so no
trailer, PR text, or session link is added; `includeCoAuthoredBy` is
deprecated and ignored once that block is set.

### Copilot

Copilot reads instructions at session start, so restart after editing them.
The digest rides a throttled `postToolUse` hook once per 10 minutes because
Copilot has no prompt-submit injection. Set `"includeCoAuthoredBy": false` in
`~/.copilot/settings.json` to drop its trailer.

### Codex

The user `AGENTS.md` loads before project instruction files. Skills live in
`~/.agents/skills/`, and subagents render to `~/.codex/agents/*.toml`.

New or changed hooks are skipped until you review and trust them through
`/hooks`; Codex prints a warning at startup if any need attention. Recent
builds add no attribution trailer.

The rendered roster loads from the global agents directory this installer
targets. Current local clients can delegate to it directly or through
applicable `AGENTS.md` and skill instructions.

To check any of this on a live session: start one, get a few messages in,
and ask *"what are your standing rules?"*
