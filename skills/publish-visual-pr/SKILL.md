---
name: publish-visual-pr
description: Prepare and publish GitHub UI pull requests using the installed yeet skill, with deterministic main-vs-head screenshots uploaded after Copilot review settles. Use when reviewers need visual proof in a polished PR body. Do not use for nonvisual PRs or as authorization to push or publish.
---

# Publish a visual PR

Make the PR easy to review without asking the reviewer to reconstruct the change locally. The body
should explain the behavior, show trustworthy before/after evidence, and name what has not been
verified.

Preparing the body and screenshots does not authorize a push, review request, or PR mutation. Only
perform those actions when the user has asked to publish or update the PR.

Assume `git`, GitHub CLI, [[yeet]], and Node are already installed.
The capture runner also needs the `playwright` package and its Chromium build resolvable (section 3). Use their existing commands and flows. Do not
install substitutes. Screenshots go up with `gh pr edit --attach` (section 5); don't host them on a
branch, a gist, or another site.

## 1. Authenticate and define the evidence

Invoke [[yeet]] and use its context and preflight checks. If `gh auth status` fails, stop and ask
the user to run `gh auth login` and complete GitHub's browser, SSO, passkey, or two-factor prompts,
then rerun `gh auth status`. Never ask the user to paste a password,
token, or one-time code into chat.

Check the upload route now rather than after the review, for the usual reasons `gh pr edit --attach`
can't be used:

- `gh pr edit --help` lists `--attach` (added in `gh` 2.99.0);
- the repository is on GitHub.com or GitHub Enterprise Cloud, not Enterprise Server;
- `gh repo view <host>/<base-owner>/<repo> --json viewerPermission` says `WRITE`, `MAINTAIN`, or
  `ADMIN` for the repository the PR targets, which a contributor working from a fork usually lacks.

When one is missing, tell the user which, and plan on the browser fallback in
[references/upload.md](references/upload.md). Upgrading `gh` only fixes the first. `gh` makes the
final decision when it uploads, so a refusal in section 5 for any other reason, such as the kind of
token it is signed in with, also means the fallback.

Read the repository's contribution guide, PR template, and release instructions. Use the PR's base
branch, defaulting to `main`, and record the comparison revisions:

```bash
git fetch origin <base-branch>
git rev-parse HEAD
git merge-base HEAD origin/<base-branch>
git rev-parse origin/<base-branch>
```

The merge base is the default Before revision because it isolates the current branch's changes and
matches the PR comparison. Record the fetched base-branch SHA too. If they differ, do not describe
the merge base as the latest base branch; label its exact SHA, and update the branch through the
repository's normal workflow before capture when the review requires the latest base branch.

Identify:

- the exact base revision and proposed head revision;
- each changed visual surface and the state needed to display it;
- behavior and controls that must remain present;
- feature flags, viewport sizes, input modes, or embedded contexts that materially change the UI;
- checks required before publication.

Take the expected behavior from requirements, the base implementation, or an independent test
oracle. Never build the oracle by transcribing what the changed page happens to render.

## 2. Write and publish the draft

Use the repository's PR template when it has one. Otherwise start from
[assets/pr-body-template.md](assets/pr-body-template.md).

Keep the body readable:

- Open with a short summary of the user-visible change and its main boundary.
- Group implementation details by topic under `## Implementation`. Do not narrate the commit or
  review history.
- Name behavior that the change deliberately preserves, especially for a visual-only change.
- Record exact verification commands and results under `## Verification`. Put unverified hardware
  or environment cases in a separate list under a plain "Still to verify:" lead-in.
- Explain how to reach a flag-gated or input-specific path.

Write the body to a temporary Markdown file. Continue the [[yeet]] workflow through its
checks, scoped commit, push, `gh pr create --draft --body-file <file>`, and Copilot request. Keep the
PR in draft. If the PR already has uploaded images, begin with its current body and edit that copy.
Rebuilding the body from an older draft can drop attachment markup.

## 3. Capture comparable images

Render the recorded base revision and current head in separate clean worktrees or checkouts. Install
dependencies in each checkout rather than sharing a dependency directory whose paths can change
asset loading. Do not rely on mutable branch names after recording the SHAs.

Create a repository-specific manifest from [references/manifest.md](references/manifest.md), then
execute the bundled runner (do not read it; the installed copy lives under `~/.claude/skills/`,
`~/.agents/skills/` on Codex, `~/.copilot/skills/` on Copilot). `playwright` must be resolvable, so
point `NODE_PATH` at a `node_modules` that contains it (install steps in the manifest reference).
Claude Code path shown; substitute the Codex or Copilot root above:

```bash
NODE_PATH=<dir>/node_modules node ~/.claude/skills/publish-visual-pr/scripts/smoke.js --manifest /absolute/path/to/visual-proof.json
```

It uses headless Playwright only for capture and reports. It does not log into GitHub, edit a pull
request, or upload anything. `checks.js` and `render.js`
in `scripts/` are internal to `smoke.js`; don't invoke them directly.

Use the same conditions on both sides:

- viewport, device scale factor, browser, color theme, fonts, and reduced-motion setting;
- frozen clock and seeded application state;
- feature flags, permissions, device capabilities, and active-session state;
- API or network stubs;
- actions, transition waits, scroll position, and crop bounds.

Capture a full viewport image for diagnosis and a focused crop for the PR. Wait for fonts,
animations, scrolling, and DOM replacement to settle before each capture. When an interaction only
exists on the head, mark it as head-only and explain why the base cannot perform it.

Label every pair with short revision identifiers. Use the recorded base revision for Before and the
current branch or PR head for After. Do not substitute a design-reference branch for the Before
side.

## 4. Gate Copilot review with the visual check

Before publishing an image, check:

- unexpected console and page errors;
- loaded font families and weights;
- required controls by accessible role and name;
- pixel changes outside the declared surface;
- identical seeded state and capture settings on both sides.

Keep any console allow-list small and trace each entry to a known offline dependency. A new error,
missing control, font failure, or leaked pixel region is a finding. Investigate it against source
before changing the manifest, crop, expected-control list, or allow-list.

Run this visual check on the draft before Copilot triage. If the head is wrong, fix it and run the
capture again. If another planned PR owns the root cause, name that PR in the body and tracking
record, then recapture once the owner lands. Do not widen the capture rules merely to produce a
green report.

Continue [[yeet]] through Copilot review, triage, accepted fixes, replies, and thread resolution.
Keep the PR in draft. Do not publish the preliminary crops while review fixes can still change the UI.
The head is settled only when the review request is no longer pending, every review body has been
read, every Copilot thread has been answered and resolved, and the head SHA has not changed during
that final check.

## 5. Finalize at the settled head

After Copilot review and its fix rounds settle:

1. Confirm the current head SHA and rerun the visual capture at that head.
2. Retrieve the PR's current body and insert a `### Screenshots` section at the end of
   `## Verification` with Before/After tables that reference the final crops as local files.
   Preserve all existing body content and attachment markup.
3. Upload the crops and update the body in one command, `gh pr edit <number> --body-file <file>
   --attach <crop> ...`, then set the display sizes in a second edit. Read
   [references/upload.md](references/upload.md) before doing this: it has the reference format the
   upload rewrites, the sizing edit, and the fallback.
4. Read the body back and confirm every image is served, the labels name the recorded base and
   settled head SHAs, required checks pass, review findings are answered, and no automated-review
   result is unread.
5. Mark the PR ready through [[yeet]] (`gh pr ready <number>`) only if section 4's visual check passed
   on the item 1 recapture at this head. Then close the review loop per [[yeet]] step 15, which
   rechecks whether the flip requested a Copilot pass and requests one manually when this head has
   none.

If the head or the recorded base revision changes after the final capture, rerun affected checks,
recapture changed surfaces, and update the body before merge.
