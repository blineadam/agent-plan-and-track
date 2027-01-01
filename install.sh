#!/usr/bin/env bash
# Install the plan-and-track agent rules, skills, and hooks into user-scope
# config for Claude Code, GitHub Copilot, and/or Codex.
#
# Usage: ./install.sh {claude|copilot|codex|all}
#
# Needs node, plus jq for the Claude and Codex targets (not Copilot); both are
# checked before anything is written. A missing jq gets an offer to install it
# through the platform's package manager: an interactive run asks first, a
# non-interactive one needs PT_INSTALL_JQ=1 to authorize it. See need_jq below.
#
# Idempotent. Re-runs re-assert the repo's intended state; your own content is kept:
#   - skills are copied (this repo is the source of truth)
#   - the core-rules digest is copied; a differing existing file is backed up to *.bak;
#     machine-specific rules belong in core-rules.local.md next to it (never touched)
#   - instruction files (CLAUDE.md / AGENTS.md / copilot-instructions.md): the repo
#     content lives inside a marker-delimited managed block that installs update in
#     place; anything outside the markers is yours and is never touched. An existing
#     file WITHOUT markers is never modified.
#   - hooks are merged only if not already installed (Claude/Codex); the Copilot hook
#     files are repo-owned and overwritten, with a *.bak backup if one differed
#   - managed defaults (Claude model=opus + Opus effort=medium + switchModelsOnFlag +
#     outputStyle=Concise + enableArtifact=false + a 30-second auto-background
#     limit for shell commands, Copilot model=auto, Codex
#     plan_mode_reasoning_effort=xhigh) are repo-owned and OVERWRITTEN on every
#     install. PT_KEEP_MODEL=1 keeps an existing per-machine model, Opus
#     effort, output-style, artifact, or auto-background choice; a Copilot
#     settings.json jq can't round-trip is left untouched.
#   - the Claude attribution block (attribution.commit="", attribution.pr="",
#     attribution.sessionUrl=false) is repo-owned and OVERWRITTEN on every
#     install, so no AI trailer, PR text, or session link is added;
#     PT_KEEP_MODEL does not cover it.
#   - mcp__claude-code-remote__add_repo is appended to Claude's permissions.deny on
#     every install, so local sessions use git and gh instead of a tool that
#     prompts on each call; existing entries are kept.
#   - a bare install never changes Claude's permission mode.
#     PT_BYPASS_PERMISSIONS=1 sets permissions.defaultMode to bypassPermissions and
#     skipDangerousModePermissionPrompt to true in ~/.claude/settings.json; leaving
#     the variable unset is the opt-out.
#   - the user's global git excludes file (whatever core.excludesfile already
#     points to, or ~/.gitignore_global if unset) gets .tasks/ appended if
#     missing, once per run regardless of target;
#     skipped if git isn't installed
#   - a previously installed skill/agent whose repo source was removed is pruned
#     on reinstall, tracked via a `.plan-and-track-manifest` in each managed dir;
#     only names a prior install recorded are ever touched (a name the manifest
#     never recorded, including user-added and office skills, is never pruned),
#     and a missing manifest prunes nothing.
#     Limitation: the prune is direct-children only, so a renamed file INSIDE a
#     still-installed skill dir, or a renamed hook script under the scripts dir,
#     is out of scope.
#
# PARITY: install.ps1 is the Windows (PowerShell) sibling of this script and must
# stay in lockstep. Any change to the managed surface here (skills, agents (the
# Claude .md copies, the Codex TOML rendering, and the Copilot .agent.md
# rendering), the core-rules digest, the instructions managed block, hook
# wiring + __SCRIPTS__ substitution (including plan-gate's two additive Claude
# PreToolUse entries, the Codex plan gate's SessionStart, apply_patch
# PreToolUse, Bash PreToolUse, and apply_patch PostToolUse entries, and
# git-guard's Bash PreToolUse entry on Claude and Codex, each with its own
# matcher + command idempotency check rather than a whole-file grep), model/
# effort defaults, the TOML upsert, the global gitignore entries, the
# manifest-based stale prune keyed by .plan-and-track-manifest) must be
# mirrored there.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MARK_BEGIN="<!-- agent-plan-and-track:begin (managed block: edit in the repo, not here) -->"
MARK_BEGIN_PREFIX="<!-- agent-plan-and-track:begin ("
MARK_END="<!-- agent-plan-and-track:end -->"

usage() {
  echo "Usage: $0 {claude|copilot|codex|all}" >&2
  exit 1
}

# Package-manager command that would install jq on this machine, or empty when
# no known manager is present. Probed with `command -v` in priority order
# rather than by parsing /etc/os-release, which varies too much across distro
# forks. brew is probed first (but skipped entirely for root: it refuses to
# run as root and offering it there would both fail and block the fallback to
# a working manager) and never sudo-prefixed, since it installs user-scoped
# (this also covers Linuxbrew). Every other manager writes system-wide, so it
# gets a sudo prefix unless we're already root; a non-root user with no sudo
# has no way to elevate and gets no offer at all.
jq_install_cmd() {
  local sudo_prefix=""
  if [ "$(id -u)" != 0 ] && command -v brew >/dev/null 2>&1; then
    echo "brew install jq"
    return 0
  fi
  if [ "$(id -u)" != 0 ]; then
    command -v sudo >/dev/null 2>&1 || return 0
    sudo_prefix="sudo "
  fi
  if   command -v apt-get >/dev/null 2>&1; then echo "${sudo_prefix}apt-get update && ${sudo_prefix}apt-get install -y jq"
  elif command -v dnf     >/dev/null 2>&1; then echo "${sudo_prefix}dnf install -y jq"
  elif command -v yum     >/dev/null 2>&1; then echo "${sudo_prefix}yum install -y jq"
  elif command -v pacman  >/dev/null 2>&1; then echo "${sudo_prefix}pacman -S --noconfirm jq"
  elif command -v zypper  >/dev/null 2>&1; then echo "${sudo_prefix}zypper --non-interactive install jq"
  elif command -v apk     >/dev/null 2>&1; then echo "${sudo_prefix}apk add --no-cache jq"
  fi
}

# jq is required for the Claude and Codex targets' JSON merges (Copilot's one
# jq-dependent step warns and skips instead). When it's missing, OFFER to
# install it rather than only printing an instruction. Installing a system
# package is outside this repo's own scope, so it is never silent: an
# interactive run asks first, and a non-interactive run (CI, a piped shell)
# neither prompts nor elevates on its own unless PT_INSTALL_JQ=1 authorizes it
# up front. Every unresolved path still exits 1, exactly like the old gate.
need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  local cmd reply
  cmd="$(jq_install_cmd)"
  if [ -z "$cmd" ]; then
    echo "error: jq is required, and no way to install it automatically was found" >&2
    echo "       (no supported package manager on PATH, or no sudo to use one)." >&2
    echo "       install jq by hand (https://jqlang.github.io/jq/download/) and re-run." >&2
    exit 1
  fi
  if [ "${PT_INSTALL_JQ:-}" = "1" ]; then
    echo "jq is missing; PT_INSTALL_JQ=1, running: $cmd"
  elif [ -t 0 ]; then
    # Prompt on stderr so it is still visible when stdout is captured.
    printf 'jq is required but not installed. Install it now with:\n  %s\nProceed? [y/N] ' "$cmd" >&2
    IFS= read -r reply || reply=""
    case "$reply" in
      y|Y|yes|Yes|YES) ;;
      *) echo "error: jq is required; install it and re-run." >&2; exit 1 ;;
    esac
  else
    echo "error: jq is required (install with: $cmd)" >&2
    echo "       not installing it automatically: this shell isn't interactive." >&2
    echo "       re-run with PT_INSTALL_JQ=1 to authorize the install." >&2
    exit 1
  fi
  # The string comes from the closed table above with no user-controlled input,
  # and the same string is both printed and run, so the offer can never describe
  # one command and execute another. eval keeps it in this shell rather than a
  # sub-shell whose semantics differ from set -euo pipefail's.
  eval "$cmd" || { echo "error: '$cmd' failed; install jq by hand and re-run." >&2; exit 1; }
  command -v jq >/dev/null 2>&1 || { echo "error: jq still not on PATH after '$cmd'." >&2; exit 1; }
}

# All three harnesses wire hooks that shell out to `node <script>.js` at
# runtime, so check once up front and fail before writing anything, rather
# than letting a missing node surface later as a silent hook failure.
need_node() {
  command -v node >/dev/null 2>&1 || { echo "error: node is required (brew install node, or see https://nodejs.org)" >&2; exit 1; }
}

# Non-Copilot skills: installed by install_claude and install_codex, skipped by
# install_copilot. Everything else under skills/ is portable and installs everywhere.
NON_COPILOT_SKILLS=("skill-comply")

# Per-destination manifest file name (see prune_stale below) recording exactly
# what this repo installed there last time, so a stale prune only ever touches a
# name it previously recorded, never one it never installed.
MANIFEST_NAME=".plan-and-track-manifest"

is_copilot_excluded() {
  local name="$1" s
  for s in "${NON_COPILOT_SKILLS[@]}"; do
    [ "$s" = "$name" ] && return 0
  done
  return 1
}

# Newline-separated skill dir basenames. scope=all lists every skills/*/;
# scope=portable skips the non-Copilot ones. Mirrors copy_skills' loop.
skill_names() {
  local scope="$1" dir name
  for dir in "$REPO_DIR"/skills/*/; do
    name="$(basename "$dir")"
    [ "$scope" = portable ] && is_copilot_excluded "$name" && continue
    printf '%s\n' "$name"
  done
}

# Newline-separated installed agent filenames for extension $1 (md|toml).
# Empty when the repo has no agents/ dir.
agent_names() {
  local ext="$1" f name
  [ -d "$REPO_DIR/agents" ] || return 0
  for f in "$REPO_DIR"/agents/*.md; do
    [ -e "$f" ] || continue
    name="$(basename "$f" .md)"
    printf '%s\n' "$name.$ext"
  done
}

# Remove repo-owned installed copies whose source left the repo, tracked by
# a per-dest manifest. Quarantines into a dot-attic rather than deleting:
# the manifest tracks NAME ownership, and a user could have installed their
# own content at a name this repo used to own, which git cannot restore. A
# failed prune warns and continues; it must never abort an install whose
# copies already succeeded. A failed quarantine also drops that entry from
# the rewritten manifest, so the item is never re-pruned: errs toward keeping
# content. No .bak (git covers repo content; the attic covers everything
# else). Rails confine deletion to direct children.
prune_stale() {
  local dest="$1" expected="$2" attic entry manifest
  manifest="$dest/$MANIFEST_NAME"
  attic="$dest/.plan-and-track-pruned"
  [ -d "$dest" ] || return 0
  # A symlinked manifest or attic would redirect our rewrite/quarantine at an
  # external target, so refuse the whole prune for this dest and leave state
  # untouched: the confinement guarantee outranks pruning one anomalous dir.
  if [ -L "$manifest" ]; then
    echo "  warn            -> $manifest is a symlink; skipping prune for $dest" >&2
    return 0
  fi
  if [ -L "$attic" ]; then
    echo "  warn            -> $attic is a symlink; skipping prune for $dest" >&2
    return 0
  fi
  if [ -f "$manifest" ]; then
    while IFS= read -r entry || [ -n "$entry" ]; do
      entry="${entry%$'\r'}"
      case "$entry" in ''|'#'*|*/*|*\\*|.*) continue ;; esac
      # Case-insensitive on purpose (parity with install.ps1's -contains): after a case-only
      # rename on a case-insensitive filesystem (macOS default), a case-sensitive match would
      # false-prune the wanted dir.
      printf '%s\n' "$expected" | grep -qixF -- "$entry" && continue
      # -e is false for a dangling symlink, so also accept -L or a stale link never prunes.
      { [ -e "$dest/$entry" ] || [ -L "$dest/$entry" ]; } || continue
      mkdir -p "$attic" || { echo "  warn            -> cannot make attic in $dest, kept $entry" >&2; continue; }
      rm -rf "${attic:?}/$entry"
      if mv "${dest:?}/$entry" "$attic/$entry" 2>/dev/null; then
        echo "  pruned          -> $dest/$entry (repo source removed; quarantined)"
      else
        echo "  warn            -> could not quarantine $dest/$entry, left in place" >&2
      fi
    done < "$manifest"
  fi
  # Atomic, fail-open rewrite: a sibling temp renamed over the manifest, so a
  # partial or failed write warns instead of aborting the installer (set -e).
  if { printf '%s\n' "# plan-and-track manifest v1"; printf '%s\n' "$expected"; } > "$manifest.tmp" && mv "$manifest.tmp" "$manifest"; then
    :
  else
    rm -f "$manifest.tmp" 2>/dev/null || :
    echo "  warn            -> could not rewrite $manifest" >&2
  fi
}

# Portable skills: every skills/*/ dir except the non-Copilot ones, so a new
# skill is picked up by re-installing with no install.sh edit.
copy_skills() {
  local dest="$1" dir name names=""
  mkdir -p "$dest"
  for dir in "$REPO_DIR"/skills/*/; do
    name="$(basename "$dir")"
    is_copilot_excluded "$name" && continue
    cp -R "${dir%/}" "$dest/"
    names="$names${names:+,}$name"
  done
  echo "  skills          -> $dest/{$names}"
}

# Claude-only subagent definitions (agents/*.md): model-tiered helpers, each
# pinned to whatever model tier its task actually needs (cheaper for routine
# delegation, stronger for high-stakes judgment calls) regardless of the main
# session's model. These are repo-owned artifacts, exactly like skills. The
# repo is the source of truth, so each install overwrites them to keep them in
# sync (customize in the repo, not in ~/.claude/agents). Every agents/*.md is
# copied, so adding one needs no edit here. No-op if the repo has no agents/ dir.
copy_agents() {
  local dest="$1" f name names=""
  [ -d "$REPO_DIR/agents" ] || return 0
  mkdir -p "$dest"
  for f in "$REPO_DIR"/agents/*.md; do
    [ -e "$f" ] || continue
    name="$(basename "$f")"
    cp "$f" "$dest/$name"
    names="$names${names:+,}${name%.md}"
  done
  [ -n "$names" ] && echo "  agents          -> $dest/{$names} (Claude-only)"
}

# Read a single-line frontmatter value for $2 out of $1's YAML frontmatter
# block (between the first and second `---` line). Matches a line starting
# with "<key>: " and, when the value's first and last characters are the same
# quote and it's at least 2 characters long, strips that matched quote pair
# and decodes its escapes: '' for single-quoted, \" and \\ for double-quoted,
# in one left-to-right pass (never sequential global replaces, which would
# mis-handle a backslash immediately before a quote). An unquoted or
# unbalanced value is returned byte-verbatim. Any other backslash escape
# inside a double-quoted value aborts the install nonzero, printing the file,
# key, and offending escape to stderr, rather than installing a silently
# corrupted rendered value into two harnesses. Doesn't handle multi-line YAML
# blocks or nested keys; every agents/*.md field this repo reads is a single
# physical line, so that's not a real limitation here. Returns '' when not found.
frontmatter_field() {
  local file="$1" key="$2"
  awk -v prefix="$key: " -v file="$file" -v key="$key" -v sq="'" -v dq='"' '
    function decode_dq(s,    i, n, c, nc, out) {
      n = length(s)
      out = ""
      i = 1
      while (i <= n) {
        c = substr(s, i, 1)
        if (c == "\\") {
          nc = substr(s, i + 1, 1)
          if (nc == dq || nc == "\\") {
            out = out nc
            i += 2
          } else {
            printf "error: %s: unhandled escape \\%s in %s frontmatter value\n", file, (nc == "" ? "<end>" : nc), key > "/dev/stderr"
            exit 2
          }
        } else {
          out = out c
          i++
        }
      }
      return out
    }
    /^---[[:space:]]*$/ { fm++; next }
    fm != 1 { next }
    index($0, prefix) == 1 {
      val = substr($0, length(prefix) + 1)
      n = length(val)
      first = substr(val, 1, 1)
      last = substr(val, n, 1)
      if (n >= 2 && first == last && (first == dq || first == sq)) {
        inner = substr(val, 2, n - 2)
        if (first == sq) {
          gsub(sq sq, sq, inner)
          val = inner
        } else {
          val = decode_dq(inner)
        }
      }
      print val
      exit
    }
  ' "$file"
}

# Everything in $1 after the closing `---` of its frontmatter block, with
# exactly one leading blank line stripped (agents/*.md all have one, matching
# the file body-vs-frontmatter separation the Codex TOML render needs raw).
agent_body() {
  awk '
    /^---[[:space:]]*$/ { fm++; next }
    fm < 2 { next }
    fm == 2 { fm++; if ($0 == "") next }
    { print }
  ' "$1"
}

# Escape a string for embedding in a basic double-quoted TOML string
# (backslashes first, then double quotes, so an escaped quote isn't
# re-escaped).
toml_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '%s' "$s"
}

# Translate the Claude source-model tiers used by agents/*.md to the pinned
# Codex model catalog. Unknown tiers fail loudly rather than silently
# inheriting the parent session's model.
codex_model() {
  local source_model="$1"
  case "$source_model" in
    fable)      printf '%s' "gpt-6-astra" ;;
    opus)       printf '%s' "gpt-5.6-sol" ;;
    sonnet)     printf '%s' "gpt-5.6-terra" ;;
    haiku)      printf '%s' "gpt-5.6-luna" ;;
    *)
      echo "error: unknown Claude agent model tier '$source_model'" >&2
      return 1
      ;;
  esac
}

# Render one agents/*.md source ($1) into a Codex-native TOML agent file at
# $2. model and model_reasoning_effort translate directly from the source
# agent's model tier and effort. developer_instructions uses a TOML literal
# triple-single-quoted string so the body needs no escaping; same documented
# tradeoff upsert_toml_default takes on TOML string handling below, and none
# of this repo's agent bodies contain a literal ''' to break it.
render_codex_agent() {
  local src="$1" dest="$2" name description source_model model effort tools sandbox_mode
  name="$(frontmatter_field "$src" name)"
  description="$(frontmatter_field "$src" description)"
  source_model="$(frontmatter_field "$src" model)"
  model="$(codex_model "$source_model")"
  effort="$(frontmatter_field "$src" effort)"
  tools="$(frontmatter_field "$src" tools)"
  case "$tools" in
    *Edit*|*Write*) sandbox_mode="workspace-write" ;;
    *)              sandbox_mode="read-only" ;;
  esac
  {
    printf 'name = "%s"\n' "$(toml_escape "$name")"
    printf 'description = "%s"\n' "$(toml_escape "$description")"
    printf 'model = "%s"\n' "$model"
    printf 'model_reasoning_effort = "%s"\n' "$effort"
    printf 'sandbox_mode = "%s"\n' "$sandbox_mode"
    printf "developer_instructions = '''\n%s\n'''\n" "$(agent_body "$src")"
  } > "$dest"
}

# Codex-native mirror of copy_agents: same source (agents/*.md), rendered into
# Codex's one-TOML-file-per-agent format at $dest/<name>.toml instead of
# copied verbatim, since Codex has no Claude-style Markdown subagent file.
# Every agents/*.md is rendered, so adding one needs no edit here. No-op if
# the repo has no agents/ dir.
copy_codex_agents() {
  local dest="$1" f name names=""
  [ -d "$REPO_DIR/agents" ] || return 0
  mkdir -p "$dest"
  for f in "$REPO_DIR"/agents/*.md; do
    [ -e "$f" ] || continue
    name="$(basename "$f" .md)"
    render_codex_agent "$f" "$dest/$name.toml"
    names="$names${names:+,}$name"
  done
  [ -n "$names" ] && echo "  agents (codex)  -> $dest/{$names}"
}

# Map $2, a comma-separated agents/*.md "tools:" frontmatter value (e.g.
# "Read, Grep, Glob"), to Copilot's own tool-alias vocabulary via the closed
# alias table (Read->read, Grep/Glob->search, Edit/Write/MultiEdit->edit,
# Bash->execute, WebFetch/WebSearch->web), deduped in first-occurrence order.
# An unknown source tool name is warned to stderr and dropped, never aborts.
# Returns the comma-space-joined, double-quoted elements for a YAML flow
# array (caller wraps in "[...]").
copilot_tools() {
  local src="$1" tools="$2" IFS=',' t alias out="" seen=","
  for t in $tools; do
    t="${t#"${t%%[![:space:]]*}"}"
    t="${t%"${t##*[![:space:]]}"}"
    [ -z "$t" ] && continue
    case "$t" in
      Read)                   alias="read" ;;
      Grep|Glob)               alias="search" ;;
      Edit|Write|MultiEdit)    alias="edit" ;;
      Bash)                    alias="execute" ;;
      WebFetch|WebSearch)      alias="web" ;;
      *)
        echo "  warn            -> $src: unknown tool '$t'; dropped from Copilot render" >&2
        continue
        ;;
    esac
    case "$seen" in
      *",$alias,"*) continue ;;
    esac
    seen="$seen$alias,"
    out="$out${out:+, }\"$alias\""
  done
  printf '%s' "$out"
}

# Render one agents/*.md source ($1) into a Copilot-native agent file at $2,
# per the GA custom-agents doc's own example frontmatter shape. Copilot keeps
# model UNSET (no Claude-to-Copilot model translation), and effort is dropped
# entirely (Copilot's agent frontmatter has no effort field). tools renders as
# a YAML flow array of double-quoted aliases via copilot_tools.
render_copilot_agent() {
  local src="$1" dest="$2" name description tools raw_tools
  name="$(frontmatter_field "$src" name)"
  description="$(frontmatter_field "$src" description)"
  # frontmatter_field gets its own assignment rather than nesting inside the
  # copilot_tools substitution: set -e only sees the exit status of the outer
  # command, so a nested frontmatter_field abort would be masked by
  # copilot_tools succeeding and would render an empty tools array.
  raw_tools="$(frontmatter_field "$src" tools)"
  tools="$(copilot_tools "$src" "$raw_tools")"
  {
    printf -- '---\n'
    printf 'name: %s\n' "$name"
    printf 'description: "%s"\n' "$(toml_escape "$description")"
    printf 'tools: [%s]\n' "$tools"
    printf -- '---\n\n'
    agent_body "$src"
  } > "$dest"
}

# Copilot-native mirror of copy_codex_agents: same source (agents/*.md),
# rendered into Copilot's one-agent-file-per-agent format at
# $dest/<name>.agent.md instead of TOML, since Copilot has no Claude-style
# Markdown subagent file either. Every agents/*.md is rendered, so adding one
# needs no edit here. No-op if the repo has no agents/ dir.
copy_copilot_agents() {
  local dest="$1" f name names=""
  [ -d "$REPO_DIR/agents" ] || return 0
  mkdir -p "$dest"
  for f in "$REPO_DIR"/agents/*.md; do
    [ -e "$f" ] || continue
    name="$(basename "$f" .md)"
    render_copilot_agent "$f" "$dest/$name.agent.md"
    names="$names${names:+,}$name"
  done
  [ -n "$names" ] && echo "  agents (copilot)-> $dest/{$names}"
}

# Write $1 (a temp file) back to $2, preserving a symlink at $2 instead of
# replacing it. Config files are often symlinked from a dotfiles repo; a plain
# `mv` would swap the link for a regular file. When $2 is a symlink we write
# through it (truncate + rewrite the target); otherwise we mv for atomicity.
write_back() {
  local tmp="$1" file="$2"
  if [ -L "$file" ]; then cat "$tmp" > "$file"; rm -f "$tmp"; else mv "$tmp" "$file"; fi
}

# Render a hook wiring template ($1) to stdout with the __SCRIPTS__ placeholder
# replaced by the resolved absolute scripts dir ($2). Baking the real path at
# install time removes all runtime $HOME expansion from hook commands, which is
# exactly what Claude Code's Windows hook-resolution bugs mishandle. $2 stays
# forward-slashed (node accepts forward slashes on Windows too, and it avoids
# JSON backslash escaping); install.ps1 mirrors this substitution 1:1.
# Uses bash literal replacement (not sed), so a home path containing sed-special
# characters like '&', '|', or '\' can't corrupt the substituted JSON.
render_hook() {
  local content
  content="$(cat "$1")"
  printf '%s\n' "${content//__SCRIPTS__/$2}"
}

# Set a repo-owned JSON default in a settings file (jq), overwriting on every
# install so a re-run re-asserts the intended value. With PT_KEEP_MODEL=1 this
# reverts to set-if-absent: an existing value is kept, an absent one still gets
# the default. $3 is a JSON value literal ('"opus"', 'true').
set_json_default() {
  local file="$1" key="$2" jqval="$3" label="$4" tmp prev
  if [ "${PT_KEEP_MODEL:-}" = "1" ] && jq -e --arg k "$key" 'has($k)' "$file" >/dev/null 2>&1; then
    printf '  %-16s-- PT_KEEP_MODEL=1; kept %s=%s\n' "$label" "$key" \
      "$(jq -r --arg k "$key" '.[$k]' "$file")"
    return 0
  fi
  prev="$(jq -r --arg k "$key" 'if has($k) then (.[$k]|tostring) else "unset" end' "$file")"
  tmp="$(mktemp)"
  jq --arg k "$key" --argjson v "$jqval" '.[$k] = $v' "$file" > "$tmp" && write_back "$tmp" "$file"
  printf '  %-16s-> %s=%s (was: %s)\n' "$label" "$key" \
    "$(jq -r --arg k "$key" '.[$k]' "$file")" "$prev"
}

# Set a repo-owned JSON default at a nested path (jq setpath), overwriting on
# every install so a re-run re-asserts the intended value. $2 is a JSON array
# path literal ('["permissions","defaultMode"]'), passed via --argjson rather
# than string-interpolated into the jq program, so a key containing a dot or
# an '@' (e.g. "frontend-design@claude-plugins-official") can never be
# reinterpreted as a path expression. $3 is a JSON value literal
# ('"bypassPermissions"', false). Not gated by PT_KEEP_MODEL unless $5 is
# passed (any value, e.g. keep): then, with PT_KEEP_MODEL=1, a path that already
# holds a non-null value is kept and an absent one still gets the default.
set_json_path() {
  local file="$1" path="$2" jqval="$3" label="$4" keep="${5:-}" tmp prev
  if [ -n "$keep" ] && [ "${PT_KEEP_MODEL:-}" = "1" ] \
    && jq -e --argjson p "$path" 'getpath($p) != null' "$file" >/dev/null 2>&1; then
    printf '  %-16s-- PT_KEEP_MODEL=1; kept %s\n' "$label" \
      "$(jq -r --argjson p "$path" '($p|join(".")) + "=" + (getpath($p)|tostring)' "$file")"
    return 0
  fi
  prev="$(jq -r --argjson p "$path" 'getpath($p) as $v | if $v == null then "unset" else ($v|tostring) end' "$file")"
  tmp="$(mktemp)"
  jq --argjson p "$path" --argjson v "$jqval" 'setpath($p; $v)' "$file" > "$tmp" && write_back "$tmp" "$file"
  printf '  %-16s-> %s (was: %s)\n' "$label" \
    "$(jq -r --argjson p "$path" '($p|join(".")) + "=" + (getpath($p)|tostring)' "$file")" "$prev"
}

# Append a string to a JSON array at a nested path if it is not there yet,
# keeping the existing entries. A missing or null array is created. $2 and $3 are
# as in set_json_path.
add_json_array_item() {
  local file="$1" path="$2" jqval="$3" label="$4" tmp
  if jq -e --argjson p "$path" --argjson v "$jqval" 'getpath($p) // [] | index([$v]) != null' "$file" >/dev/null 2>&1; then
    printf '  %-16s-- already has %s\n' "$label" "$jqval"
    return 0
  fi
  tmp="$(mktemp)"
  jq --argjson p "$path" --argjson v "$jqval" 'setpath($p; (getpath($p) // []) + [$v])' "$file" > "$tmp" && write_back "$tmp" "$file"
  printf '  %-16s-> added %s\n' "$label" "$jqval"
}

# Set a top-level (root-table) TOML `key = "value"`, overwriting on every install.
# TOML has no jq, so this stays dependency-free. Scope is the ROOT table (lines
# before the first [section]); a same-named key inside a [section] is a different
# key and is never touched. An absent key is PREPENDED as the file's first line,
# which is unambiguously a root assignment (never captured by a [section], never
# inside a multiline """...""" value). A present root key has its line replaced in
# place. Documented limit, out of scope by design: this is a line-based scan, so a
# root-region multiline ("""...""") value whose interior line reads like `key =` or
# a `[section]` header could fool it into rewriting string content. Codex
# config.toml has no such strings, so we accept that over shipping a TOML parser.
upsert_toml_default() {
  local file="$1" key="$2" val="$3" tmp
  mkdir -p "$(dirname "$file")"
  [ -f "$file" ] || : > "$file"
  if awk -v key="$key" '
      seen { next }                                  # ignore everything after the first section
      /^[[:space:]]*\[/ { seen = 1; next }           # first [section] ends the root table
      $0 ~ "^[[:space:]]*" key "[[:space:]]*=" { found = 1 }
      END { exit found ? 0 : 1 }
    ' "$file"; then
    tmp="$(mktemp)"
    awk -v key="$key" -v val="$val" '
      !seen && /^[[:space:]]*\[/ { seen = 1 }        # first [section] ends the root table
      !done && !seen && $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
        print key " = \"" val "\""; done = 1; next   # replace the root key in place
      }
      { print }
    ' "$file" > "$tmp" && write_back "$tmp" "$file"
    echo "  plan-mode effort-> $key = \"$val\" set in $(basename "$file")"
  else
    tmp="$(mktemp)"
    { echo "$key = \"$val\""; cat "$file"; } > "$tmp" && write_back "$tmp" "$file"
    echo "  plan-mode effort-> $key = \"$val\" prepended in $(basename "$file")"
  fi
}

# Ensure the user's *global* git excludes file ignores the per-project
# .tasks/ scratch folder the plan-and-track and
# capture-lesson skills create in whatever repo they run in (not just this
# one, so this belongs in the global excludes file, not this repo's own
# .gitignore). No-op if git isn't installed: gh has no gitignore concept of
# its own, so there's nothing to configure without git. Respects an existing
# core.excludesfile instead of assuming ~/.gitignore_global, since git only
# honors whatever that setting actually points to.
install_global_gitignore() {
  command -v git >/dev/null 2>&1 || {
    echo "Global gitignore (skipped: git not found)"
    return 0
  }
  echo "Global gitignore"
  local target
  target="$(git config --global --path core.excludesfile 2>/dev/null || true)"
  if [ -z "$target" ]; then
    target="$HOME/.gitignore_global"
    git config --global core.excludesfile "$target"
    echo "  core.excludesfile -> $target (was unset)"
  else
    echo "  core.excludesfile -> $target (existing)"
  fi
  mkdir -p "$(dirname "$target")"
  [ -f "$target" ] || : > "$target"
  if [ -s "$target" ] && [ -n "$(tail -c 1 "$target")" ]; then
    echo >> "$target"
  fi
  local entry added=""
  for entry in .tasks/; do
    grep -qxF "$entry" "$target" 2>/dev/null && continue
    echo "$entry" >> "$target"
    added="$added${added:+, }$entry"
  done
  if [ -n "$added" ]; then
    echo "  entries         -> added $added to $target"
  else
    echo "  entries         -- already present in $target"
  fi
}

install_digest() {
  local dest="$1"
  mkdir -p "$(dirname "$dest")"
  if [ -f "$dest" ] && ! cmp -s "$REPO_DIR/rules/core-rules.md" "$dest"; then
    cp "$dest" "$dest.bak"
    echo "  (existing digest differed; backed up to $dest.bak)"
  fi
  cp "$REPO_DIR/rules/core-rules.md" "$dest"
  echo "  rules digest    -> $dest"
}

install_instructions() {
  local dest="$1" tmp
  mkdir -p "$(dirname "$dest")"
  if [ ! -f "$dest" ]; then
    { echo "$MARK_BEGIN"; cat "$REPO_DIR/rules/agent-guidelines.md"; echo "$MARK_END"; } > "$dest"
    echo "  instructions    -> $dest"
  elif grep -qF "$MARK_BEGIN_PREFIX" "$dest"; then
    tmp="$(mktemp)"
    awk -v prefix="$MARK_BEGIN_PREFIX" -v begin="$MARK_BEGIN" -v end="$MARK_END" -v src="$REPO_DIR/rules/agent-guidelines.md" '
      index($0, prefix) == 1 { print begin; while ((getline line < src) > 0) print line; close(src); skip = 1; next }
      $0 == end   { skip = 0 }
      !skip' "$dest" > "$tmp" && mv "$tmp" "$dest"
    echo "  instructions    -> managed block updated in $dest (content outside markers untouched)"
  else
    echo "  instructions    -- $dest exists without managed markers; NOT modified." \
         "Move the shared section into a '$MARK_BEGIN' ... '$MARK_END' block to make it updatable."
  fi
}

install_claude() {
  echo "Claude Code (user scope: ~/.claude)"
  copy_skills "$HOME/.claude/skills"
  local non_copilot_skill
  for non_copilot_skill in "${NON_COPILOT_SKILLS[@]}"; do
    cp -R "$REPO_DIR/skills/$non_copilot_skill" "$HOME/.claude/skills/"
    echo "  skill (non-Copilot) -> ~/.claude/skills/$non_copilot_skill"
  done
  prune_stale "$HOME/.claude/skills" "$(skill_names all)"
  copy_agents "$HOME/.claude/agents"
  prune_stale "$HOME/.claude/agents" "$(agent_names md)"
  install_digest "$HOME/.claude/core-rules.md"
  install_instructions "$HOME/.claude/CLAUDE.md"
  mkdir -p "$HOME/.claude/scripts"
  # core-rules digest hook (shared script): replaces the old inline `cat` command.
  cp "$REPO_DIR/hooks/core-rules-digest.js" "$HOME/.claude/scripts/core-rules-digest.js"
  echo "  digest script   -> ~/.claude/scripts/core-rules-digest.js"
  # strategic-compact auto-suggest hook (Claude-only): script + PreToolUse hook.
  cp "$REPO_DIR/hooks/claude/suggest-compact.js" "$HOME/.claude/scripts/suggest-compact.js"
  echo "  compact script  -> ~/.claude/scripts/suggest-compact.js"
  # delivery-gate pre-finish Stop hook (shared Claude+Codex script): + Stop hook.
  cp "$REPO_DIR/hooks/delivery-gate.js" "$HOME/.claude/scripts/delivery-gate.js"
  echo "  delivery script -> ~/.claude/scripts/delivery-gate.js"
  # gateguard fact-forcing edit gate (shared universal script): + PreToolUse hook.
  cp "$REPO_DIR/hooks/gateguard.js" "$HOME/.claude/scripts/gateguard.js"
  echo "  gateguard script-> ~/.claude/scripts/gateguard.js"
  # git-guard destructive-git-command gate (shared universal script): + PreToolUse hook.
  cp "$REPO_DIR/hooks/git-guard.js" "$HOME/.claude/scripts/git-guard.js"
  echo "  git-guard script-> ~/.claude/scripts/git-guard.js"
  # plan-gate plan-and-track enforcement (Claude-only script): + PreToolUse hook.
  cp "$REPO_DIR/hooks/claude/plan-gate.js" "$HOME/.claude/scripts/plan-gate.js"
  echo "  plan-gate script-> ~/.claude/scripts/plan-gate.js"
  need_jq
  local settings="$HOME/.claude/settings.json" tmp
  mkdir -p "$HOME/.claude"
  [ -f "$settings" ] || echo '{}' > "$settings"
  # Repo-owned model defaults, re-asserted on every install (PT_KEEP_MODEL=1 keeps
  # an existing per-machine choice): opus runs Opus in every mode;
  # switchModelsOnFlag=true lets Claude Code switch to another model when
  # a message is flagged by safety measures, instead of pausing the session. See
  # https://code.claude.com/docs/en/model-config and
  # https://code.claude.com/docs/en/settings-reference#switchmodelsonflag.
  set_json_default "$settings" model '"opus"' "model default"
  set_json_default "$settings" switchModelsOnFlag true "safety-switch"
  # Repo-owned Opus effort level, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): medium is Opus 5.6's own default and
  # Anthropic's recommended starting point for it. Opus ignores a top-level
  # effortLevel in user settings, so this per-model entry under modelSettings is
  # what resets a machine still holding an earlier level. See
  # https://code.claude.com/docs/en/settings-reference#modelsettings. The entry is
  # keyed by the opus alias rather than a model ID so it follows the alias to newer
  # Opus releases: Claude Code 2.1.306 reads an alias key, though the docs only
  # describe ID keys. A level saved with /effort lands under the model ID and
  # outranks this entry.
  set_json_path "$settings" '["modelSettings","opus","effortLevel"]' '"medium"' "opus effort" keep
  # Repo-owned Opus auto-compact window, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): Claude Code 2.1.334 moved Opus's default
  # auto-compact threshold to about 400K tokens, so this entry holds compaction at the
  # full 1M window. See
  # https://code.claude.com/docs/en/settings-reference#modelsettings (needs Claude
  # Code v2.1.288 or later). Keyed by the opus alias like the effort entry above; a
  # window saved with /autocompact or /config lands under the model ID and outranks
  # this entry.
  set_json_path "$settings" '["modelSettings","opus","autoCompactWindow"]' '1000000' "opus compact" keep
  # Repo-owned output-style default, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): Concise trims narration in responses.
  # Requires Claude Code v2.1.237 or later; installing over an older CLI leaves
  # the key set but the style unrecognized until the CLI is upgraded.
  set_json_default "$settings" outputStyle '"Concise"' "output style"
  # Repo-owned artifact toggle, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): enableArtifact=false turns off the
  # Artifact tool, which publishes HTML pages to claude.ai. Per
  # https://code.claude.com/docs/en/settings-reference#enableartifact a false in
  # any file turns the tool off and no file turns it back on, so re-enabling
  # means setting this same key to true and installing with PT_KEEP_MODEL=1.
  # The precedence-exceptions table at https://code.claude.com/docs/en/settings
  # adds that overriding a managed true this way needs Claude Code v2.1.242 or
  # later. docs/installers.md carries the context rationale and how it was
  # tested.
  set_json_default "$settings" enableArtifact false "artifact toggle"
  # Repo-owned auto-background limit, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): a foreground shell command still running
  # after 30 seconds moves to the background, so a slow one doesn't hold up the
  # session. Unset, it runs in the foreground until its own timeout. The value is a
  # string because env entries are. See https://code.claude.com/docs/en/env-vars.
  set_json_path "$settings" '["env","CLAUDE_CODE_AUTO_BACKGROUND_TIMEOUT_MS"]' '"30000"' "auto-background" keep
  # Repo-owned plugin disable, re-asserted on every install: this repo ships its
  # own frontend-design skill, and the frontend-design@claude-plugins-official
  # plugin bundles a second skill of the same name, a routing collision.
  set_json_path "$settings" '["enabledPlugins","frontend-design@claude-plugins-official"]' false "plugin disable"
  # Repo-owned attribution block, re-asserted on every install: this repo's
  # no-AI-self-attribution rule made mechanical, since the deprecated
  # includeCoAuthoredBy covers only the co-author trailer and PR text, not the
  # session link. See https://code.claude.com/docs/en/settings-reference#attribution.
  set_json_path "$settings" '["attribution","commit"]' '""' "attribution"
  set_json_path "$settings" '["attribution","pr"]' '""' "attribution"
  set_json_path "$settings" '["attribution","sessionUrl"]' false "attribution"
  # Repo-owned deny rule, added on every install: add_repo prompts even under
  # bypassPermissions, where allow rules have no effect, and local sessions reach
  # GitHub through git and gh. docs/installers.md has the details.
  add_json_array_item "$settings" '["permissions","deny"]' '"mcp__claude-code-remote__add_repo"' "deny rule"
  # Bypass posture is opt-in only (PT_BYPASS_PERMISSIONS=1): a bare install must
  # never silently stop a stranger's sessions from asking before tool calls.
  if [ "${PT_BYPASS_PERMISSIONS:-}" = "1" ]; then
    set_json_path "$settings" '["permissions","defaultMode"]' '"bypassPermissions"' "permission mode"
    set_json_path "$settings" '["skipDangerousModePermissionPrompt"]' true "dangerous skip"
  else
    printf '  %-16s-- PT_BYPASS_PERMISSIONS not set; posture left alone\n' "permission mode"
  fi
  local cscripts="$HOME/.claude/scripts"
  # Match either the new digest command (core-rules-digest) or an old install's
  # inline `cat ...core-rules.md`, so upgrading never double-merges the hook.
  if grep -q 'core-rules' "$settings"; then
    echo "  digest hook     -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/claude/settings-hooks.json" "$cscripts") \
      '.hooks.UserPromptSubmit = ((.hooks.UserPromptSubmit // []) + $h[0].hooks.UserPromptSubmit)' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  digest hook     -> merged into $settings (UserPromptSubmit)"
  fi
  if grep -q 'suggest-compact' "$settings"; then
    echo "  compact hook    -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/claude/pretooluse-compact.json" "$cscripts") \
      '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + $h[0].hooks.PreToolUse)' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  compact hook    -> merged into $settings (PreToolUse, all tools)"
  fi
  if grep -q 'delivery-gate' "$settings"; then
    echo "  delivery hook   -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/claude/stop-delivery-gate.json" "$cscripts") \
      '.hooks.Stop = ((.hooks.Stop // []) + $h[0].hooks.Stop)' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  delivery hook   -> merged into $settings (Stop; warn-only, DELIVERY_GATE_BLOCK=1 to enforce)"
  fi
  if grep -q 'gateguard' "$settings"; then
    echo "  gateguard hook  -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/claude/pretooluse-gateguard.json" "$cscripts") \
      '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + $h[0].hooks.PreToolUse)' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  gateguard hook  -> merged into $settings (PreToolUse on edits; GATEGUARD_DISABLED=1 to turn off)"
  fi
  # Per-entry check (matcher + command, not the coarse `grep -q 'git-guard'`
  # this repo already moved plan-gate off of above): a whole-file grep would
  # be fooled by any other occurrence of 'git-guard' in the file, for example
  # a user permission-allowlist entry naming the script path, and silently
  # leave the actual hook entry missing after it was deleted.
  local gitguard_cmd="node \"$cscripts/git-guard.js\""
  local gitguard_present
  gitguard_present="$(jq --arg m 'Bash' --arg c "$gitguard_cmd" \
    '[.hooks.PreToolUse[]? | select(.matcher == $m) | .hooks[]? | select(.command == $c)] | length > 0' "$settings")"
  if [ "$gitguard_present" = true ]; then
    echo "  git-guard hook  -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/claude/pretooluse-git-guard.json" "$cscripts") \
      '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + $h[0].hooks.PreToolUse)' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  git-guard hook  -> merged into $settings (PreToolUse on Bash; GITGUARD_DISABLED=1 to turn off)"
  fi
  # plan-gate ships as TWO separate PreToolUse entries (Skill+todo.md edits,
  # and Bash git/gh mutations) pointing at the same command, added additively
  # rather than as one combined entry so a user who deletes just one gets it
  # re-added without disturbing the other. Per-entry jq checks (matcher +
  # command, not the old coarse `grep -q 'plan-gate'`) mirror the Codex
  # plan-gate pilot's PreToolUse/PostToolUse pair-repair above: append
  # whichever of the two entries is absent.
  local plan_cmd="node \"$cscripts/plan-gate.js\""
  local plan_stamp_present plan_bash_present
  plan_stamp_present="$(jq --arg m 'Skill|Edit|Write|MultiEdit' --arg c "$plan_cmd" \
    '[.hooks.PreToolUse[]? | select(.matcher == $m) | .hooks[]? | select(.command == $c)] | length > 0' "$settings")"
  plan_bash_present="$(jq --arg m 'Bash' --arg c "$plan_cmd" \
    '[.hooks.PreToolUse[]? | select(.matcher == $m) | .hooks[]? | select(.command == $c)] | length > 0' "$settings")"
  if [ "$plan_stamp_present" = true ] && [ "$plan_bash_present" = true ]; then
    echo "  plan-gate hook  -- already present in settings.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile stamp <(render_hook "$REPO_DIR/hooks/claude/pretooluse-plan-gate.json" "$cscripts") \
      --slurpfile bash <(render_hook "$REPO_DIR/hooks/claude/pretooluse-plan-gate-bash.json" "$cscripts") \
      --argjson add_stamp "$([ "$plan_stamp_present" = true ] && echo false || echo true)" \
      --argjson add_bash "$([ "$plan_bash_present" = true ] && echo false || echo true)" \
      'if $add_stamp then .hooks.PreToolUse = ((.hooks.PreToolUse // []) + $stamp[0].hooks.PreToolUse) else . end
       | if $add_bash then .hooks.PreToolUse = ((.hooks.PreToolUse // []) + $bash[0].hooks.PreToolUse) else . end' \
      "$settings" > "$tmp" && write_back "$tmp" "$settings"
    echo "  plan-gate hook  -> merged into $settings (PreToolUse on Skill+todo.md edits and Bash git/gh mutations, file writes, and todo.md shell writes; PLANGATE_DISABLED=1 to turn off, PLANGATE_MUTATION_THRESHOLD to tune the mutation count)"
  fi
  echo "  done. New Claude Code sessions pick this up automatically."
}

install_copilot() {
  echo "GitHub Copilot (user scope: ~/.copilot)"
  copy_skills "$HOME/.copilot/skills"
  prune_stale "$HOME/.copilot/skills" "$(skill_names portable)"
  copy_copilot_agents "$HOME/.copilot/agents"
  prune_stale "$HOME/.copilot/agents" "$(agent_names "agent.md")"
  install_digest "$HOME/.copilot/core-rules.md"
  install_instructions "$HOME/.copilot/copilot-instructions.md"
  # Repo-owned Copilot model default, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): "auto" lets Copilot route to the best
  # model per task (https://github.blog/changelog/2026-07-01-copilot-cli-auto-model-selection-routes-based-on-task).
  # Applied only when the settings file parses as plain JSON: a JSONC file with
  # comments jq can't round-trip is left untouched (warn).
  local csettings="$HOME/.copilot/settings.json"
  if ! command -v jq >/dev/null 2>&1; then
    echo "  model default   -- jq not found; skipping Copilot model default (add \"model\":\"auto\" by hand)"
  elif [ -f "$csettings" ] && ! jq empty "$csettings" >/dev/null 2>&1; then
    echo "  model default   -- $csettings isn't plain JSON (JSONC comments?); NOT modified. Add \"model\":\"auto\" by hand."
  else
    [ -f "$csettings" ] || echo '{}' > "$csettings"
    set_json_default "$csettings" model '"auto"' "model default"
  fi
  mkdir -p "$HOME/.copilot/hooks" "$HOME/.copilot/scripts"
  local cscripts="$HOME/.copilot/scripts" rendered
  # Shared scripts: the core-rules digest (replaces the old inline bash+jq
  # throttle, so Copilot no longer needs jq at runtime) and the universal
  # gateguard. UNVERIFIED: the Copilot CLI wasn't available to test against
  # locally; the wire format follows the docs + the proven core-rules.json shape.
  cp "$REPO_DIR/hooks/core-rules-digest.js" "$cscripts/core-rules-digest.js"
  echo "  digest script   -> ~/.copilot/scripts/core-rules-digest.js"
  cp "$REPO_DIR/hooks/gateguard.js" "$cscripts/gateguard.js"
  echo "  gateguard script-> ~/.copilot/scripts/gateguard.js"
  cp "$REPO_DIR/hooks/git-guard.js" "$cscripts/git-guard.js"
  echo "  git-guard script-> ~/.copilot/scripts/git-guard.js"
  # Repo-owned hook wiring, overwritten each install (with a .bak if it differed).
  # Compare against the RENDERED template (paths already substituted), not the raw
  # template, or the baked-in path would always read as "changed" and re-.bak.
  local chook="$HOME/.copilot/hooks/core-rules.json"
  rendered="$(mktemp)"
  render_hook "$REPO_DIR/hooks/copilot/core-rules.json" "$cscripts" > "$rendered"
  if [ -f "$chook" ] && ! cmp -s "$rendered" "$chook"; then
    cp "$chook" "$chook.bak"
    echo "  (existing hook differed; backed up to $chook.bak)"
  fi
  cp "$rendered" "$chook"; rm -f "$rendered"
  echo "  hook            -> ~/.copilot/hooks/core-rules.json (postToolUse, 10-min throttle)"
  local ghook="$HOME/.copilot/hooks/pretooluse-gateguard.json"
  rendered="$(mktemp)"
  render_hook "$REPO_DIR/hooks/copilot/pretooluse-gateguard.json" "$cscripts" > "$rendered"
  if [ -f "$ghook" ] && ! cmp -s "$rendered" "$ghook"; then
    cp "$ghook" "$ghook.bak"
    echo "  (existing gateguard hook differed; backed up to $ghook.bak)"
  fi
  cp "$rendered" "$ghook"; rm -f "$rendered"
  echo "  gateguard hook  -> ~/.copilot/hooks/pretooluse-gateguard.json (preToolUse on create|edit)"
  local gghook="$HOME/.copilot/hooks/pretooluse-git-guard.json"
  rendered="$(mktemp)"
  render_hook "$REPO_DIR/hooks/copilot/pretooluse-git-guard.json" "$cscripts" > "$rendered"
  if [ -f "$gghook" ] && ! cmp -s "$rendered" "$gghook"; then
    cp "$gghook" "$gghook.bak"
    echo "  (existing git-guard hook differed; backed up to $gghook.bak)"
  fi
  cp "$rendered" "$gghook"; rm -f "$rendered"
  echo "  git-guard hook  -> ~/.copilot/hooks/pretooluse-git-guard.json (preToolUse on bash|powershell; GITGUARD_DISABLED=1 to turn off)"
  echo "  done. Hooks need node at runtime. Start a NEW copilot session to load."
}

install_codex() {
  echo "Codex (user scope: ~/.codex; skills in ~/.agents/skills)"
  copy_skills "$HOME/.agents/skills"
  local non_copilot_skill
  for non_copilot_skill in "${NON_COPILOT_SKILLS[@]}"; do
    cp -R "$REPO_DIR/skills/$non_copilot_skill" "$HOME/.agents/skills/"
    echo "  skill (non-Copilot) -> ~/.agents/skills/$non_copilot_skill"
  done
  prune_stale "$HOME/.agents/skills" "$(skill_names all)"
  copy_codex_agents "$HOME/.codex/agents"
  prune_stale "$HOME/.codex/agents" "$(agent_names toml)"
  install_digest "$HOME/.codex/core-rules.md"
  install_instructions "$HOME/.codex/AGENTS.md"
  # Repo-owned plan-mode default, re-asserted on every install: raise reasoning effort in
  # Plan mode only, leaving the execution model and effort untouched. Codex has no
  # plan-mode model swap (no opusplan analog), so effort is the only phase-specific
  # lever. Not gated by PT_KEEP_MODEL (that opt-out covers model, output-style,
  # artifact, and auto-background settings only).
  upsert_toml_default "$HOME/.codex/config.toml" "plan_mode_reasoning_effort" "xhigh"
  need_jq
  local hooks="$HOME/.codex/hooks.json" cscripts="$HOME/.codex/scripts" tmp
  mkdir -p "$HOME/.codex" "$cscripts"
  [ -f "$hooks" ] || echo '{"hooks":{}}' > "$hooks"
  # Shared scripts: the core-rules digest (replaces the old inline `cat`) plus
  # gateguard + delivery-gate, plus the Codex-specific plan gate.
  # Codex's Stop payload and apply_patch PreToolUse are Claude-shaped, so the
  # universal scripts run here unchanged (dialect sniffed at runtime).
  cp "$REPO_DIR/hooks/core-rules-digest.js" "$cscripts/core-rules-digest.js"
  cp "$REPO_DIR/hooks/gateguard.js" "$cscripts/gateguard.js"
  cp "$REPO_DIR/hooks/git-guard.js" "$cscripts/git-guard.js"
  cp "$REPO_DIR/hooks/delivery-gate.js" "$cscripts/delivery-gate.js"
  cp "$REPO_DIR/hooks/codex/plan-gate-pilot.js" "$cscripts/plan-gate.js"
  echo "  scripts         -> ~/.codex/scripts/{core-rules-digest,gateguard,git-guard,delivery-gate,plan-gate}.js"
  # Match either the new digest command or an old install's inline `cat ...core-rules.md`,
  # so upgrading never double-merges the hook.
  if grep -q 'core-rules' "$hooks"; then
    echo "  hook            -- already present in hooks.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/codex/hooks.json" "$cscripts") \
      '.hooks.UserPromptSubmit = ((.hooks.UserPromptSubmit // []) + $h[0].hooks.UserPromptSubmit)' \
      "$hooks" > "$tmp" && write_back "$tmp" "$hooks"
    echo "  hook            -> merged into $hooks (UserPromptSubmit, per turn)"
  fi
  if grep -q 'gateguard' "$hooks"; then
    echo "  gateguard hook  -- already present in hooks.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/codex/pretooluse-gateguard.json" "$cscripts") \
      '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + $h[0].hooks.PreToolUse)' \
      "$hooks" > "$tmp" && write_back "$tmp" "$hooks"
    echo "  gateguard hook  -> merged into $hooks (PreToolUse on apply_patch; GATEGUARD_DISABLED=1 to turn off)"
  fi
  # Per-entry check (matcher + command, not the coarse `grep -q 'git-guard'`
  # this repo already moved plan-gate off of above): a whole-file grep would
  # be fooled by any other occurrence of 'git-guard' in the file, for example
  # a user permission-allowlist entry naming the script path, and silently
  # leave the actual hook entry missing after it was deleted.
  local gitguard_cmd="node \"$cscripts/git-guard.js\""
  local gitguard_present
  gitguard_present="$(jq --arg m 'Bash' --arg c "$gitguard_cmd" \
    '[.hooks.PreToolUse[]? | select(.matcher == $m) | .hooks[]? | select(.command == $c)] | length > 0' "$hooks")"
  if [ "$gitguard_present" = true ]; then
    echo "  git-guard hook  -- already present in hooks.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/codex/pretooluse-git-guard.json" "$cscripts") \
      '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + $h[0].hooks.PreToolUse)' \
      "$hooks" > "$tmp" && write_back "$tmp" "$hooks"
    echo "  git-guard hook  -> merged into $hooks (PreToolUse on Bash; GITGUARD_DISABLED=1 to turn off)"
  fi
  if grep -q 'delivery-gate' "$hooks"; then
    echo "  delivery hook   -- already present in hooks.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/codex/stop-delivery-gate.json" "$cscripts") \
      '.hooks.Stop = ((.hooks.Stop // []) + $h[0].hooks.Stop)' \
      "$hooks" > "$tmp" && write_back "$tmp" "$hooks"
    echo "  delivery hook   -> merged into $hooks (Stop; warn-only, DELIVERY_GATE_BLOCK=1 to enforce)"
  fi
  local plan_pre_cmd="node \"$cscripts/plan-gate.js\" --pre"
  local plan_post_cmd="node \"$cscripts/plan-gate.js\" --post"
  local plan_session_cmd="node \"$cscripts/plan-gate.js\" --session-start"
  local plan_session_start plan_apply_pre plan_bash_pre plan_apply_post
  plan_session_start="$(jq --arg matcher 'startup|resume' --arg command "$plan_session_cmd" '[.hooks.SessionStart[]? | select(.matcher == $matcher) | .hooks[]? | select(.command == $command)] | length > 0' "$hooks")"
  plan_apply_pre="$(jq --arg matcher 'apply_patch' --arg command "$plan_pre_cmd" '[.hooks.PreToolUse[]? | select(.matcher == $matcher) | .hooks[]? | select(.command == $command)] | length > 0' "$hooks")"
  plan_bash_pre="$(jq --arg matcher 'Bash' --arg command "$plan_pre_cmd" '[.hooks.PreToolUse[]? | select(.matcher == $matcher) | .hooks[]? | select(.command == $command)] | length > 0' "$hooks")"
  plan_apply_post="$(jq --arg matcher 'apply_patch' --arg command "$plan_post_cmd" '[.hooks.PostToolUse[]? | select(.matcher == $matcher) | .hooks[]? | select(.command == $command)] | length > 0' "$hooks")"
  if [ "$plan_session_start" = true ] && [ "$plan_apply_pre" = true ] && [ "$plan_bash_pre" = true ] && [ "$plan_apply_post" = true ]; then
    echo "  plan-gate hook  -- already present in hooks.json"
  else
    tmp="$(mktemp)"
    jq --slurpfile h <(render_hook "$REPO_DIR/hooks/codex/plan-gate-pilot-hooks.json" "$cscripts") \
      --argjson add_apply_pre "$([ "$plan_apply_pre" = true ] && echo false || echo true)" \
      --argjson add_bash_pre "$([ "$plan_bash_pre" = true ] && echo false || echo true)" \
      --argjson add_apply_post "$([ "$plan_apply_post" = true ] && echo false || echo true)" \
      --argjson add_session_start "$([ "$plan_session_start" = true ] && echo false || echo true)" \
      'if $add_session_start then .hooks.SessionStart = ((.hooks.SessionStart // []) + $h[0].hooks.SessionStart) else . end
       | if $add_apply_pre then .hooks.PreToolUse = ((.hooks.PreToolUse // []) + [$h[0].hooks.PreToolUse[] | select(.matcher == "apply_patch")]) else . end
       | if $add_bash_pre then .hooks.PreToolUse = ((.hooks.PreToolUse // []) + [$h[0].hooks.PreToolUse[] | select(.matcher == "Bash")]) else . end
       | if $add_apply_post then .hooks.PostToolUse = ((.hooks.PostToolUse // []) + $h[0].hooks.PostToolUse) else . end' \
      "$hooks" > "$tmp" && write_back "$tmp" "$hooks"
    echo "  plan-gate hook  -> repaired in $hooks (SessionStart baseline + apply_patch PreToolUse/PostToolUse + Bash PreToolUse; mutation gate blocks at PLANGATE_MUTATION_THRESHOLD)"
  fi
  echo "  done. Hooks need node at runtime. Start a new codex session to load."
}

[ $# -eq 1 ] || usage
case "$1" in
  claude|copilot|codex|all) ;;
  *)                        usage ;;
esac

need_node
# Ahead of install_global_gitignore and any target, so a declined or
# unresolvable jq offer leaves the machine byte-for-byte untouched instead of
# aborting mid-Claude-install. Copilot is excluded: it needs no jq. The
# per-target need_jq calls inside install_claude/install_codex stay as the
# real gate; this one only moves the failure forward.
case "$1" in claude|codex|all) need_jq ;; esac
install_global_gitignore
echo

case "$1" in
  claude)  install_claude ;;
  copilot) install_copilot ;;
  codex)   install_codex ;;
  all)     install_claude; echo; install_copilot; echo; install_codex ;;
esac
