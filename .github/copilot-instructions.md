# Code reviews

Repository conventions live in [AGENTS.md](../AGENTS.md), in
[.ai-style-rules.md](../.ai-style-rules.md), and in the path-scoped files under
`.github/instructions/` (`general`, `docs`, `scripts`), which restate rules
from `.ai-style-rules.md`, `AGENTS.md`, `rules/agent-guidelines.md`, the
README, the `docs/` pages, and `skills/inherit-legacy-style/SKILL.md`. This
file covers how to review, not what the conventions are.

Do not comment on what CI already blocks: ESLint and markdownlint (the rules in
`eslint.config.js` and `.markdownlint-cli2.jsonc`), the installer smoke test
(install layout, hook wiring, skill and agent frontmatter prechecks, rendered
agent mappings, the digest-preview, shell-segment parity, and doc link and shape
guards, the script fixture runners), the PR body lint (heading set, em dashes,
emoji), and CodeQL, which runs from GitHub's default setup rather than a
workflow file in this repo. Everything else in the instruction files is enforced
only by review, so do comment on it.

Review correctness first, then readability, then maintainability. Say plainly
which findings block a merge and which are suggestions, and give the reason a
finding matters rather than asserting it.

The bar is "better", not "perfect". A PR that improves the codebase should not
be held up over style preferences no written convention supports.
