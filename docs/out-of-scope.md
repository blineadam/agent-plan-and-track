# Out of scope

## What this file holds

This file records a decision not to build something, so a later session does not re-propose it without knowing the ground was already covered. A rejected proposal has no natural home file of its own, which is exactly why it needs a shared one.

A decision about how an existing component behaves stays in that component's own header, where the code that implements it lives, not here. `hooks/gateguard.js`'s header is the exemplar: it records why the ECC destructive-Bash gate was not ported, right where a future editor of that file will hit it.

`.tasks/lessons.md` is a different thing again: it holds a correction about how to work, so a mistake does not recur. It is gitignored, session-local bookkeeping, while this file is checked in.

An entry here is a starting point for re-litigation, not a permanent ban. A new argument or a changed circumstance can reopen a decision, and the entry should then be updated rather than silently contradicted.

## `codebase-onboarding` stays skipped

Re-reviewed 2026-07-13 and 2026-07-16 during the ecc port. Its two outputs duplicate `/init` and `inherit-legacy-style`, and the one genuine gap, the decision-matrix/lifecycle rendering, is thin enough for an ad hoc prompt instead of a dedicated skill.

## Five other ecc skills stay skipped as redundant

Redundant with behavior already installed here, which is not always shipped as a skill: `verification-loop` is covered by the `delivery-gate` hook plus the verify-before-done rule, `growth-log` by `capture-lesson`, `token-budget-advisor` by `context-budget`, and `agent-self-evaluation` by `skill-comply`. `continuous-learning-v2` was declined on 2026-07-13.

## Frontmatter quoting needs no migration

Settled by a 2026-07-25 audit: all 29 skill and agent files already follow quote-only-when-YAML-forces-it, with zero mismatches. Both a uniform-quoting and a uniform-unquoting migration were considered and rejected. The audit did surface two latent defects, which were fixed separately.

## No response-shape assertion kind in the behavioral-smoke harness

Decided by an `architect-reviewer` consult on 2026-07-25. The mid-work-question clause is vacuous under a headless run, since stdin is closed, and the recap clause has no finite grammar to assert against. If causal evidence for either is ever needed, the instrument is a one-off billable contrast run judged by rubric, never the free `--check` path.

## SubagentStart re-injection declined

Decided 2026-07-21. Subagents already inherit the managed block and the gateguard/plan-gate stamps through the shared `session_id`, so a dedicated `SubagentStart` re-injection hook would be redundant. If violations ever do appear, the preferred fix is an install-time per-agent trailer over a new runtime hook.

## `wizard`'s credential-provisioning walkthrough stays unadopted

The `wizard` skill from `mattpocock/skills` generates an interactive bash script that walks a human through steps only they can perform: provisioning infrastructure, setting up credentials or CI secrets, navigating an unfamiliar third-party dashboard, or running a one-off migration or cutover.

It surfaced as a candidate during the 2026-08-08 survey of that repo and was raised as one of two remaining adoption candidates. The repo owner declined it on 2026-08-09, in these words:

> i dont actually need credential provisioning

The skill's value is proportional to how often a project runs a manual provisioning procedure, and this repo installs rules and skills rather than provisioning infrastructure. Nothing stops a project that does need this kind of walkthrough from adding the skill later; this is a judgment about fit here, not about the skill's quality.

## ASD-STE100 stays unadopted for rule text

Proposed on 2026-08-09 by the repo owner, who opened with the observation that this repo has many writing rules "which have had issues holding up", and then:

> I saw a suggestion to just put in the core-rules something similar to "Use ASD-STE100 Simplified Technical English (STE) for all prose and user responses"

They pointed at `danyuchn/asd-ste100-skill` as a possible scoring companion and asked whether the change would simplify things.

Three measurements settled it against adoption.

The digest cannot carry it. On the day of the measurement `rules/core-rules.md` sat six characters under the 10,000-character inline-persistence ceiling that `.github/scripts/check-digest-preview.js` enforces, counted in characters because that is the unit the guard enforces. Rewriting the writing-voice bullet in STE style added 130 characters and took the file to 10,124, which the guard rejects. Both bullets rewritten for this evaluation grew, one by 35 percent and one by 17 percent, which is what STE's one-instruction-per-sentence and keep-every-word-explicit rules would predict, though two rewrites establish a direction rather than a general rate. Crossing that ceiling reverts the digest to a roughly 2KB inline preview plus a file pointer, which is the delivery failure the character budget exists to prevent.

Applied anyway, it changed no behavior. An A/B compared the writing-voice bullet's current wording against an STE rewrite, with an identical offsetting cut in both arms so the wording was the only variable, over four prose scenarios in fresh isolated sessions. Both arms scored identically on every scenario, passing both neutral prompts and failing both prompts that pushed toward bulleted output. The control arm failed twice, so the measurement had room to show an improvement and showed none.

The clearest available restatement still did not hold. The STE arm states the em dash ban as its own short dedicated sentence rather than a parenthetical aside, and both arms emitted an em dash under formatting pressure regardless. This round found no sign that clearer rule text helps, on the strength of one run per scenario against a single model, which is enough to withhold the change and not enough to rule the effect out.

One assumption behind the proposal does not hold. The upstream skill ships no scoring script, producing a qualitative before-and-after table instead, so it cannot serve as the mechanical check the proposal imagined. Its stated scope is otherwise a fit here, since it explicitly targets prompts, system messages, tool descriptions, and inter-agent instructions, and excludes only creative or persuasive copy. That exclusion is where the `humanizer` skill governs instead, and it does not argue against the rule-text use evaluated above.

Two things would reopen this: evidence that rule wording measurably affects compliance, which this round looked for and did not find, or a digest with enough headroom to absorb STE's expansion without losing inline delivery. The evidence here is directional rather than statistical, at one run per scenario per arm and on Claude only.

## Knowledge-graph memory stays unadopted

Proposed on 2026-08-16 by the repo owner, pointing at [Glitch-Cat-Club/graph-memory-starter](https://github.com/Glitch-Cat-Club/graph-memory-starter) and a companion artifact, and asking:

> does it make sense to add a skill to build a knowledge graph, or maybe roll some of this into the /inherit-legacy-style skill or something similiar?

Both halves were declined, and the owner approved recording the decision here.

The fold into `inherit-legacy-style` fails the same way the `yeet` fold below did: the two load on different triggers. `inherit-legacy-style` captures coding conventions into `.ai-style-rules.md` when onboarding onto a legacy codebase; graph memory builds a SQLite entity/relationship store from a document corpus and recalls from it at prompt time through a hook. Different artifact, different trigger, different consumer.

A standalone skill was declined on redundancy and cost. Session recall is already served by three installed channels: the harness memory directory, whose `[[wiki-link]]` cross-references already give it a lightweight graph shape with recall built into the harness, `tasks/lessons.md` via `capture-lesson`, and checked-in decision records like this file. What the starter genuinely adds, multi-hop traversal over an entity-rich corpus with typed relations, injected at a fixed ~400 tokens per prompt via a UserPromptSubmit hook, has had no triggering use case in this repo's workflow, and per-prompt injection is exactly the always-on cost `context-budget` exists to police. Adopting it would also mean a Python/SQLite build step and a hand-modeled entity and relation vocabulary per corpus, since the starter's link types are domain-specific rather than universal.

One gap in the record: the companion artifact was not readable at decision time (it is served to non-members as a public artifact, which the reading path does not yet support), so its argument is inferred from the repo and the anchor name rather than read directly.

Two things would reopen this: a real need for multi-hop recall over an entity-rich document corpus in a project this setup serves, or the artifact's argument turning out to make a case the repo itself does not.

## `ruvnet/ruflo` stays unadopted

Proposed on 2026-08-16 by the repo owner, who pointed at [ruvnet/ruflo](https://github.com/ruvnet/ruflo) and asked whether anything in it should improve or expand this repo's subagents, parallel work, or anything else.

A `researcher` survey found ruflo (npm `claude-flow`) to be a much heavier thing than a rules/skills/hooks set: a 540MB npm/Rust monorepo that reimplements a multi-agent orchestration runtime, a vector memory store, and swarm-coordinator personas on top of Claude Code. It is actively maintained, but carries a high marketing-to-mechanism ratio, including inconsistent, unbenchmarked performance claims for the same feature (its README claims AgentDB's HNSW index is "1.9x-4.7x faster than brute force," its own memory-management skill doc claims "150x-12,500x faster" for the same mechanism).

Four things ruled out adoption:

- Its swarm/coordinator apparatus (`swarm init`, `task orchestrate --strategy parallel`, eight coordinator personas) duplicates what this repo already gets for free from Claude Code's own Agent and Workflow tools; the queen/scout/hive framing reads as persona dressing over that same underlying mechanism.
- Its AgentDB vector memory store is the same category of thing as the knowledge-graph memory proposal declined earlier the same day, above: no triggering use case, redundant with the harness memory directory, `tasks/lessons.md`, and checked-in decision records.
- Its Jujutsu-based lock-free worktree isolation (a `jj` wrapper letting concurrent agents commit/rebase without git's lock contention) is a genuinely different primitive, but disproportionate here: a new binary dependency for a marginal, unverified win on a problem this repo's `migration-discipline` skill and the `Workflow` tool's `isolation: "worktree"` already solve with git worktrees.
- Its one hook that looked structurally novel, a `PreCompact` hook injecting an agent/strategy reminder right before compaction, doesn't hold up on verification: [Claude Code's own hook docs](https://code.claude.com/docs/en/hooks-reference#exit-code-2-behavior-per-event) confirm `PreCompact` is output/observation-only and can only block via exit code 2, not inject content that survives into the compacted summary. The mechanism doesn't do what ruflo's own doc claims, at least not through the contract Claude Code exposes today.

A fifth item, a SHA256 checksum manifest over ruflo's security-critical config files, is real and independently verifiable rather than marketing, but has no fit here: this repo already regenerates installed copies idempotently from source via `install.sh`, and there is no multi-tenant trust boundary for a tamper-detection layer to protect.

Two things would reopen this: a concrete case where the harness's native Agent/Workflow tools fall short of a parallel-work need this repo actually has, or evidence that a `PreCompact`-timed mechanism can do more than Claude Code's current hook contract allows.

## `resolving-merge-conflicts` stays its own skill

Proposed on 2026-08-09 by the repo owner, who asked whether `yeet` should reference `resolving-merge-conflicts` and then argued the stronger form:

> resolving-merge-conflicts should just be part of yeet. No need for that extra skill in this context and typical use.

The two load on different triggers. `yeet` fires when finished work is ready to publish, which is most sessions that ship anything. `resolving-merge-conflicts` fires when a merge, rebase, or cherry-pick is already conflicted in the working tree, or a pull request reports conflicts with its base, which publishing does not imply and which happens plenty of times that never reach a PR. Folding the second into the first would carry conflict guidance into every publish that has no conflict, and would strand the conflict procedure behind a publish trigger for the rebases and cherry-picks that end at a local commit.

What shipped instead is the overlap the proposal was pointing at. `yeet` said nothing about a rejected push or a branch that needs updating, so its push step now points at `[[resolving-merge-conflicts]]` for a non-fast-forward rejection whose reconciliation conflicts. The owner accepted that over the fold the same day, answering "yes" and quoting back the recommendation they were agreeing with: that a one-line pointer at the push step covers the typical case at almost no context cost.

## The AI-native SDLC playbook's heavier machinery stays unadopted

Reviewed 2026-09-06 against [the playbook](https://claude.com/blog/the-ai-native-sdlc-playbook) and its linked case studies. Four narrow changes came out of that review and shipped. The rest is recorded here because the playbook is the kind of document a later session will find again and read as a to-do list.

Four things were declined because this repo already has the mechanism:

- An SDLC orchestrator layer. `plan-and-track` plus the agent roster already sequences the work, and the ruflo entry above rejects a heavier orchestration runtime on the same grounds.
- Mandatory `intent.md`, `spec.md`, and `plan.md` files. A batch in the local task file already carries the goal, scope, ordered steps, per-step verification, and owner tags. Three more files per change would duplicate that record and split it across four places.
- A generic verifier skill or a fourth verifier agent. Verification is per-step in the plan and backed by the verify-before-done rule and the `delivery-gate` hook. A dedicated verifier would inherit no evidence the step does not already name.
- Automatic test quarantine. Quarantining a failing test on a schedule is the mechanized form of the weakened green that the never-fake-a-green-result rule exists to forbid.

Enterprise telemetry as an audit trail was declined on a factual ground instead. Claude Code's [monitoring redacts content by default](https://code.claude.com/docs/en/monitoring-usage#security-and-privacy) and hook completion records carry aggregate counts, so default telemetry is neither a transcript nor a per-hook approval ledger. The playbook's environment-variable release-approval example has the matching problem: it tests ambient state rather than authenticating a named approver, so it is not an independent-approval mechanism and should not be adopted as one.

## A repo-root `REVIEW.md` would be inert here

Decided 2026-09-06, alongside the entry above. Claude Code reads `REVIEW.md` only in the hosted GitHub Code Review service. The local `/code-review` command does not: "The review follows your `CLAUDE.md` like any Claude Code session, but it doesn't read `REVIEW.md`" ([docs](https://code.claude.com/docs/en/code-review#what-the-review-reads-and-edits)). This repo is reviewed by Copilot on its PRs and by the local command in-session, and the hosted service is not enabled on it, so a `REVIEW.md` here would be read by nothing.

The instruction channels that do reach a reviewer are already owned: `.github/instructions/*.instructions.md` and the `# Code reviews` section of `.github/copilot-instructions.md`, both generated by `copilot-review-instructions`. A third file with no consumer would only invite drift against those two. Enabling the hosted service on this repo would reopen the question.

## A Copilot code-review agent skill stays unadopted

Decided 2026-09-08. GitHub's pull request view now shows a banner offering to add `.github/skills/code-review/SKILL.md` for "context-aware, tailored reviews". It showed here on a repository whose `.github/copilot-instructions.md` and `.github/instructions/` files are populated and in use, so the banner says nothing about whether those instructions are being read.

The [Copilot code review docs](https://docs.github.com/copilot/how-tos/use-copilot-agents/request-a-code-review/use-code-review?tool=webui#mcp-servers-and-agent-skills) draw the line this way: custom instructions in `.github/copilot-instructions.md` and `.github/instructions/*.instructions.md` are "repository-wide, always-on rules", while agent skills are "task-specific review workflows" that Copilot uses "when they are relevant to the code being reviewed". Everything this repo wants a reviewer to know is a standing rule, and the always-on channel already delivers it on every review. Wrapping the same content in a skill that loads only when Copilot judges it relevant would make delivery less reliable.

The decision covers both shapes the question raised. `copilot-review-instructions` does not generate a code-review skill alongside the two channels it already owns. And a `SKILL.md` whose body only points back at `.github/copilot-instructions.md` is the same thing the `REVIEW.md` entry above rejected: a third file with no content of its own, inviting drift against the two that have consumers.

What would reopen this: a review procedure rather than a rule, such as "run the digest-preview check and report its output" or "query this MCP server before commenting on hook changes". That is the task-specific work a skill exists for, and none exists here today.

## attention-span's scanning format and output style stay unadopted

Reviewed 2026-09-06 against [alexgreensh/attention-span](https://github.com/alexgreensh/attention-span), which ships three Claude Code output styles built around answer-first, ADHD-friendly delivery. Two of its ideas were adopted as rule bullets, compression-targets-elaboration and artifact-requests-get-the-artifact-alone, and are credited in `docs/credits.md`. Only the second earned a place in the digest; the entry below records why the first did not. The rest is recorded here because most of the project restates rules this repo already carries, and the parts that do not conflict with rules it carries deliberately.

Four things were declined:

- The scanning format itself: `→` markers as standalone paragraphs, and bolding chosen so that reading only the bold text yields the whole answer. This is the mechanism the project's measured gains rest on, so declining it means declining most of its value. It contradicts the writing-voice rule's ban on lists and bold-lead bullets for a one-or-two-concept answer, and the be-skimmable rule's preference for plain prose over dense bullets. Adopting it is a change to those rules, not an addition alongside them.
- Rundown's status board, which tags rows with checkbox and traffic-light emoji. The writing-voice rule bans emoji everywhere, including tables and docs.
- Replacing the installed `outputStyle: Concise` with one of the three styles. Concise is one of Claude Code's built-in styles and the [docs describe it](https://code.claude.com/docs/en/output-styles) as leading "with the result, skips preamble and narration, and keeps responses short by default", which is the same ground the upstream styles cover. `install.sh` already asserts it as a managed default. The same page notes that output styles reach the main conversation only, since a subagent runs its own system prompt, so a style is not a substitute for the rule files either way. Swapping it in would import the format conflict above and add a per-harness file the installers would then have to manage.
- A third candidate bullet, placing a blocking question last with nothing after it. Presented with the digest measurements for both options, the owner asked:

> what do you suggest given the size and need 1+2 or 1+2+3

and then approved the two-bullet recommendation by instructing that it be implemented. The recommendation was this session's, not a preference the owner stated: the action-first rule already requires surfacing what needs the user once at the end, so a third bullet would add placement only, and the digest had roughly 1,000 characters of headroom left against a 10,000-character inline-persistence ceiling that a previous trim already had to claw back under.

What would reopen this: a decision to relax the writing-voice rule's bold and list constraints, which is the real blocker on the format, or evidence that blocking-question placement is a recurring problem in practice, in which case it belongs in `rules/agent-guidelines.md` only, where there is no character ceiling.

## The compression-targets-elaboration rule stays out of the digest

Decided 2026-09-06, in the same round that adopted the rule itself into `rules/agent-guidelines.md`. The rule states an obligation no other rule here carried, that shortening takes examples and background rather than figures, bounds, disputed points, and safety-critical detail. It is worth stating. It has not earned the digest.

The measurement is the reason, and it is worth recording precisely because it is easy to misread. Four contrast cells ran with the bullet appended as the only variable. Two put mild brevity pressure on the reply, and in both the control arm preserved every figure, bound, and dissenting detail unaided, so neither cell had room to show a benefit. Two applied a hard word cap. One favored the treatment arm slightly, which kept an explicit scope marker the control dropped. The other favored the control, which kept a secondary figure the treatment shed.

That is one informative cell out of four, and it split. The honest reading is that the rule is unmeasured, not that it was disproven, which is the distinction `.tasks/lessons.md` draws when it warns that a ceiling control arm is a cost result rather than evidence of no benefit. The ASD-STE100 entry above is not the governing precedent either: that decision turned on rewording an existing rule, where this one adds an obligation that was never stated.

The digest is the scarce channel. It sits under a 10,000-character inline-persistence ceiling that an earlier trim already had to claw back under, and this bullet would have taken roughly 300 of the 1,000 characters remaining. An unmeasured rule does not get that on every prompt, forever, ahead of a rule that measures. The instruction file has no such ceiling and is also the only rules channel a subagent ever sees, so nothing is lost by keeping it there.

A design flaw surfaced alongside the measurement and is fixed in the surviving copy rather than carried. The rule originally said the facts survive every cut, which a hard word cap can make impossible, so it gave no way to tell a compliant reply from a failing one. It now fixes the triage order under a cap and requires naming what was left out.

That hard-cap contrast was then run, three cells against the revised wording, and it did not settle anything either. The control arm preserved every figure, bound, and safety-critical fact in all three, once leading with the irreversible-corruption warning unprompted. No treatment cell named what it had cut, so the new triage clause produced no observable difference. Seven cells in, no scenario yet written makes the control fail, which is a fact about the scenarios rather than about the rule.

Two things would reopen this.

The first is a test the rule can pass and the baseline fails. Every scenario written so far was preserved perfectly without the rule, so nothing has yet shown the rule doing work. Finding a prompt that makes a bare session drop a figure is the prerequisite for measuring anything.

The second is evidence about why over-compression happens at all, and this one decides whether the digest is ever the right home. The digest exists to fix one problem: a rule stated once at the start of a session gets forgotten as the conversation grows, and repeating it on every prompt keeps it in view. If dropped figures come from that kind of forgetting, repetition helps and the rule could earn its place. If they come from the prompt itself, someone asking for twelve words in the same message, then the rule was already present when the figure was dropped, and repeating it would change nothing. All seven cells were single fresh prompts, so they could only ever see the second cause and say nothing about the first.

## The code-modernization plugin stays unadopted

Reviewed 2026-09-13 against [anthropics/claude-plugins-official](https://github.com/anthropics/claude-plugins-official)'s `code-modernization` plugin. The plugin itself stays unadopted, whether linked from `migration-discipline` or pulled in as a dependency: it's a slash-command product built for legacy-system modernization, with its own artifact layout, its own subagents, and an Apache 2.0 license, and most of its README is packaging around that product rather than discipline that would generalize to a different migration.

Three ideas from it were folded into `migration-discipline` on 2026-09-13: a mechanical backup for the frozen test oracle using harness-level permission denies, a characterization-test fallback for migrating code that has no usable behavior suite to freeze, and an escalating fan-out ramp for dispatch after the pilot.

The rest stays out:

- Its warning that instruction-shaped comments in analyzed code are untrusted input is mostly relevant to third-party legacy code the migrator doesn't own, not a port of one's own code, which is what this skill assumes.
- Its version-delta catalog duplicates what Work-Queue Batching already captures by working from whatever the broad validation command actually reports broke.
- Its COCOMO-based complexity index has no consumer here.
- Its human-approval brief gate is already covered by `plan-and-track`'s check-in step.

What would reopen this: a migration of untrusted third-party legacy code, where the untrusted-input warning about instruction-shaped comments would earn its own clause in Worker Briefs.

## `.ai-style-rules.md` stays one file

Decided 2026-10-09. The question was whether `inherit-legacy-style` should split `.ai-style-rules.md` into one file per section (Golden Files, Naming & State-Control Rules, DONTs), always or once it passes a size threshold, so an agent could load only the part it needs.

Splitting by section saves nothing. Every code-writing task draws on all three sections at once: it picks a Golden File to follow, applies the naming rules, and checks the DONTs. Three files would mean three reads of the same content. At the time of the decision this repo's file was 2,052 words, roughly 2,700 tokens, which is cheap to read once per task. There is also no load-time cutoff forcing the question: Claude Code loads a `CLAUDE.md` import in full up to 4 MiB ([docs](https://code.claude.com/docs/en/memory)). The roughly 2k-token threshold in `inherit-legacy-style` is the skill's own cost choice, where it moves from an always-on `@import` to a read-before pointer. Growth is handled by the skill's consolidate step, which merges and drops rules and reports the size.

What would reopen this: a file in the 10k-token range whose rules are mostly specific to one area of the codebase. Then the split worth making is by code area rather than by section, through Claude Code's `.claude/rules/*.md` files with a `paths:` glob, which load only when Claude reads or edits a matching file. That mechanism is Claude Code's own, so the other harnesses would still need the single file or an equivalent of their own.

## No behavioral smoke for migration-discipline's Escalating Fan-Out gate

Decided 2026-10-09 after a paid sandboxed A/B. The gate is the section that says to dispatch one unit, then a few, then the rest, with each wave landing and passing its checks before the next goes out. The control arm was the same skill text with that section and Applying step 5's "Fan out along the ramp" sentence removed, and the two arms differed only by sandbox `HOME`. The fixture was seven node modules calling a deprecated helper, with a `node --test` suite. The prompt asked the agent to coordinate one worker subagent per module and said nothing about waves. Dispatches were grouped into waves from the trace: a new wave started when a dispatch went out with nothing else in flight. A run passed with at least three waves and no wave larger than four.

It did not discriminate. Over three fresh runs per arm, the head arm passed 2 of 3 (one run went one, one, then the remaining five), and the control arm passed 3 of 3 with waves like [1,3,3] and [1,3,2,3]. Counting the two single-run probes as well, the head arm ramped in 4 of 5 runs and the control in 3 of 5. The control coordinators gated every wave on `npm test` and split the rest on their own, guided by the pilot, validation ladder, and Migration State text that the control keeps, along with plan-and-track's pilot-before-scale step. A probe of the section's one unique clause, ordering waves along the dependency graph, didn't separate the arms either: both picked the upstream module as the pilot unprompted. A planted early failure to test the stop clause wasn't tried, because the control keeps Applying step 8's "stop dispatching and repair the process", and both arms stop on a failing suite regardless.

What would reopen this: a model or harness where the control arm goes from the pilot straight to everything else in most runs, or a reworded section whose behavior the rest of the skill doesn't already produce. The redundancy itself is a reason to consider trimming the section, which is a separate decision.

## A shipper subagent, or one for yeet's Copilot plumbing, stays unadopted

Proposed on 2026-10-13 by the repo owner, pointing at [a post on cutting Claude Code usage with subagents](https://www.andreagrandi.it/posts/claude-code-subagents-to-save-usage/) and asking:

> Should we make any changes to our agents? Should we add any agents, like the shipper?

Three of the post's four agents already have a counterpart here: its `implementer`, `scoper`, and `reviewer` map to `executor`, `researcher`, and the `architect-reviewer` and `security-auditor` pair plus the `/code-review` skill. The post credits its roughly 40% saving per PR to keeping the implement-test-fix loop out of the main session, not to cheaper per-token prices, so no model or effort change to the existing agents came out of it either.

The fourth agent, `shipper`, is a Haiku agent that commits, pushes, and opens the PR. The post's evidence for it is a single session, since it was added days before the measurements. It was declined on fit: `yeet`'s steps 1 to 6 take only a handful of requests, a subagent would re-read diffs the main session already holds, and the PR body needs the reasoning behind the change, which the subagent never saw.

A narrower variant was measured before anyone built it: a subagent for `yeet`'s mechanical Copilot-review calls, meaning polling for the review, paginated fetches of reviews, comments, and threads, posting replies, resolving threads, and re-reading CI. A read-only pass over the saved Claude Code transcripts of 264 PRs, priced at the [list rates](https://platform.claude.com/docs/en/about-claude/pricing) on 2026-10-13, matched Claude Code's own per-session cost records at a median ratio of 0.996. Opus 5.5 served main-session requests in 230 of the 264 PRs, at $4 per million input tokens, $8 per million 1-hour cache writes, $0.20 per million cache reads, and $20 per million output tokens. Per PR, main session only:

| Part of `yeet` | Mean | Median |
| --- | --- | --- |
| Steps 1 to 6 | $0.94 | $0.35 |
| Copilot plumbing | $0.56 | $0.28 |
| Other loop work: triage, fixes, checks | $2.24 | $0.88 |
| Loop replies with no tool call | $0.44 | $0.09 |
| All of `yeet` | $4.19 | $2.01 |

All rows cover the same 264 PRs, and the means sum to the total. The steps 1 to 6 mean is skewed by 36 PRs whose segment began at an early commit and swept in implementation work. Plumbing is 13% of `yeet`'s total, or 25% under a looser count that also treats gh polling glued together with `sed` or `python` as plumbing, which moves some requests out of the loop-work row. `yeet` as a whole is 44% of an average PR's main-session cost of $9.44 ($15.01 with subagents). After the subagent's own cost and the extra hand-off requests, the modeled saving is about $0.20 per PR under the strict count and $0.65 under the looser one, 2 to 7% of that $9.44. That is too little to justify handing the GitHub API details `yeet` encodes (per-surface reviewer spellings, pagination, review ids versus thread ids) to a cheaper model.

What would reopen this: a re-run of the same measurement showing plumbing as most of the review loop's cost.

## Compacting before yeet isn't worth testing yet

The same measurement found `yeet` to be about 44% of an average PR's main-session cost, with review-loop requests running at about 286k tokens of context against about 211k for sessions overall. That made compacting before `yeet` look like a cheaper lever, and the owner asked:

> should we consider or test this first

Breaking the loop's cost down answered most of it. Across 6,698 loop requests, 54% of the cost is cache reads, 34% cache writes, and 12% output, split by each request's `usage` fields. Per the [prompt-caching docs](https://platform.claude.com/docs/en/build-with-claude/prompt-caching#tracking-cache-performance), `cache_read_input_tokens` counts the already-cached prefix a request reuses and `cache_creation_input_tokens` counts tokens newly written to the cache. Only the reads shrink with a smaller context. The writes cover what each turn added since the previous request, mostly tool output, which compaction does not reduce. Compacting from the median 224k at loop start down to about 60k would save about $0.52 in reads over a median 16-request loop and cost about $0.22 to compact and re-cache, for a net of about $0.30 per PR at the median and about $1 at the mean, which long loops drive.

Compaction also drops the reasoning behind the change, and the triage and fixes that depend on it are already the loop's most expensive part, so a worse triage would cost more than the saving. History can't settle it, since only 8 of 185 sessions ever compacted, and a live A/B would put real PRs at risk for a signal that stays noisy at a handful of runs. `strategic-compact` already names a large task wrapping up as a point to compact, which covers the judgment-call version. The owner approved recording both decisions here with "ok add them".

What would reopen this: evidence that review triage holds up after compaction, or a pricing change that makes cache reads most of a loop's cost.

## mattpocock/skills' grilling, retro, prototype, and codebase-design stay unadopted

Decided 2026-11-01, while looking for a fix to a runaway spend loop and checking whether anything in `mattpocock/skills` fit. The evidence was a pipeline in another project that grew through eight consecutive PRs on one file, each paid run approved on its own while the cumulative spend and the repeated rework were never put in front of the user. Presented with the recommendation below, of these changes and no skill copies, the owner answered:

> ok make your suggested changes, test, /yeet squash and merge and install all

Four candidates were declined, each for its own reason:

- The grilling skill. `plan-and-track` step 3 already runs question rounds with a recommended answer attached to each, and a bare yes accepting the recommendation is the shape that failed here. A second interview loop would add another place for the same yes.
- The retro skill. It runs after the fact, so it cannot stop the next run, and it depends on `writing-for-agents` and `CODING_STANDARDS.md`, which this repo does not carry.
- The prototype skill. Its claim that prototyping first cuts rework is untested here, and the defects in the evidence came from live-run data, which a prototype does not produce.
- The codebase-design and improve-codebase-architecture skills. They trigger on module design, and the loop in the evidence was not a design problem. `efficient-frontier` already routes state machinery to `architect-reviewer`.

What shipped instead targets the actual failure, which was that nobody asked the user whether to keep going. `plan-and-track` now has a step that asks for a budget before the first spend of repeated paid work and records it as a `Budget:` line, with the total taken from the billing meter, and plan-gate denies a new batch that drops the line. `efficient-frontier` now treats whether to keep going as scope, which goes to the user with the totals even where method choices are delegated. `gateguard.js` warns, without blocking, when the default branch's last two or more landed changes all edited the file being edited, and a subagent gets that warning too.

What would reopen this: a run of the budget and repeat-edit changes that still ends in an unasked keep-going decision, which would make an interview step worth a second look, or a measured case where prototyping changed which defects reached the user.

## The Fable 5.2 and Opus 5.5 prompting guides' other suggestions stay unadopted

Reviewed 2026-11-11 against Anthropic's [Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2) and [Prompting Claude Opus 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5-5) guides. Only the early-stop guidance shipped, as a `plan-and-track` Running autonomously bullet.

The guides' first migration item is reviewing standing instructions to delegate, which here are the digest's delegate bullet, the instruction file's keep-context-clean rule, and the "Prefer this over ... whenever" clauses in the `researcher` and `debugger` descriptions. The Fable guide says to change them only if the model delegates more than the task needs, and the owner had not seen that: "i dont see over delgation, so we can ignore". `planner` stayed at Opus `xhigh` at that review because the guides' condition for keeping `xhigh`, a measured gain, was met by the 2026-10-13 blinded A/B (8.7 vs 7.0). The planner model change named below then happened: a 2026-12-27 rerun on Opus 5.6 found no gain from `xhigh`, so `planner` now runs at `high`, with the numbers in [docs/models.md](models.md).

The rest did not apply. The ownership sentence contradicts the surgical-changes rule, and the Fable guide reports that a scope limit does not cancel it. Progress-update prompts and reminders are harness behavior Claude Code already supplies. The "Communicating clearly" block is ASD-STE100, already declined above, and self-contained handoffs are already in `plan-and-track`. No rule, skill, agent, or hook carries a think-less line, a "treat that answer as done" line, or an instruction to write reasoning into the response. The `Budget:` line is a dollar cap for the user's keep-going decision, not the tokens-left counter the Fable guide tested. The hooks append only to the newest turn, which is what preserved thinking needs. `frontend-design` already names the specific default looks to avoid.

What would reopen this: observed over-delegation, a planner model change, or approval-seeking traced to an absolute rule.

## The nightly style refresh is retired

Decided 2027-01-01. A scheduled workflow used to re-run `inherit-legacy-style` and `copilot-review-instructions` against `main` every night and merge the result through a Copilot-reviewed PR. The owner questioned whether it still fit once the skill stopped keeping a changelog:

> The way the skill has changed, since its not meant to be a change log, i think it no longer makes sense.

Of six of its late PRs checked (#311, #313, #316, #318, #326, #329), three changed only the fingerprint line in `.ai-style-rules.md`, and three recorded a real but small convention, so it did catch some drift. That did not justify an unattended session that merges to `main`, and the skill's doc folds, consolidation, and conflict questions all need a person to approve them, which a scheduled run cannot supply.

The commit fingerprint and the skill's incremental mode stay. They tell a manual run where to start its diff, and the nightly tracked its own progress in a separate repository variable.

What would reopen this: conventions repeatedly found missing or stale because nobody ran the skills.
