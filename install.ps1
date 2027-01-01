<#
.SYNOPSIS
  Install the plan-and-track agent rules, skills, and hooks into user-scope
  config for Claude Code, GitHub Copilot, and/or Codex on Windows.

.DESCRIPTION
  Windows (PowerShell) sibling of install.sh. Entry point:
      powershell -ExecutionPolicy Bypass -File install.ps1 all
  (also accepts claude | copilot | codex). Targets Windows PowerShell 5.1,
  which ships with Windows, so it uses only built-in cmdlets and .NET, never jq.

  Idempotent, exactly like install.sh. Re-runs re-assert the repo's intended
  state; your own content is kept:
    - skills are copied (this repo is the source of truth)
    - the core-rules digest is copied; a differing existing file is backed up to
      *.bak; machine-specific rules belong in core-rules.local.md (never touched)
    - instruction files (CLAUDE.md / AGENTS.md / copilot-instructions.md): repo
      content lives inside a marker-delimited managed block that installs update
      in place; content outside the markers is yours. A file WITHOUT markers is
      never modified.
    - hooks are merged only if not already installed (Claude/Codex); the Copilot
      hook files are repo-owned and overwritten, with a *.bak if one differed
    - managed defaults (Claude model=opus + Opus effort=medium + switchModelsOnFlag +
      outputStyle=Concise + enableArtifact=false + a 30-second auto-background
      limit for shell commands, Copilot model=auto, Codex
      plan_mode_reasoning_effort=xhigh) are repo-owned and OVERWRITTEN on every
      install. PT_KEEP_MODEL=1 keeps an existing per-machine model, Opus
      effort, output-style, artifact, or auto-background choice; a Copilot
      settings.json that isn't plain JSON is left alone.
    - the Claude attribution block (attribution.commit="", attribution.pr="",
      attribution.sessionUrl=false) is repo-owned and OVERWRITTEN on every
      install, so no AI trailer, PR text, or session link is added;
      PT_KEEP_MODEL does not cover it.
    - mcp__claude-code-remote__add_repo is appended to Claude's permissions.deny on
      every install, so local sessions use git and gh instead of a tool that
      prompts on each call; existing entries are kept.
    - a bare install never changes Claude's permission mode.
      PT_BYPASS_PERMISSIONS=1 sets permissions.defaultMode to bypassPermissions and
      skipDangerousModePermissionPrompt to true in ~/.claude/settings.json; leaving
      the variable unset is the opt-out.
    - the user's global git excludes file (whatever core.excludesfile already
      points to, or ~/.gitignore_global if unset) gets .tasks/ appended if
      missing, once per run regardless of target;
      skipped if git isn't installed
    - a previously installed skill/agent whose repo source was removed is
      pruned on reinstall, tracked via a `.plan-and-track-manifest` in each
      managed dir; only names a prior install recorded are ever touched
      (a name the manifest never recorded, including user-added and office
      skills, is never pruned), and a missing manifest prunes nothing.
      Limitation: the prune is
      direct-children only, so a renamed file INSIDE a still-installed skill
      dir, or a renamed hook script under the scripts dir, is out of scope.

  PARITY: this script and install.sh must stay in lockstep. Any change to the
  managed surface (skills, agents (the Claude .md copies, the Codex TOML
  rendering, and the Copilot .agent.md rendering), the core-rules digest, the
  instructions managed block, hook wiring + __SCRIPTS__ substitution
  (including plan-gate's two additive Claude PreToolUse entries, the Codex
  plan gate's SessionStart, apply_patch PreToolUse, Bash PreToolUse, and
  apply_patch PostToolUse entries, and git-guard's Bash PreToolUse entry on
  Claude and Codex, each with its own matcher + command idempotency check
  rather than a whole-file substring check), model/effort defaults, the TOML
  upsert, the global gitignore entries, the manifest-based stale prune keyed by
  .plan-and-track-manifest) must be mirrored in both. See install.sh for the
  same note.
#>
param([string]$Target)

$ErrorActionPreference = 'Stop'

$RepoDir = $PSScriptRoot
# Home base: %USERPROFILE% on Windows; fall back to $HOME so the script is
# testable on macOS/Linux with pwsh. Both resolve to the same layout install.sh
# builds under $HOME.
$HomeDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }

$MarkBegin       = '<!-- agent-plan-and-track:begin (managed block: edit in the repo, not here) -->'
$MarkBeginPrefix = '<!-- agent-plan-and-track:begin ('
$MarkEnd         = '<!-- agent-plan-and-track:end -->'

# Non-Copilot skills: installed by Install-Claude and Install-Codex, skipped by
# Install-Copilot. Everything else under skills/ is portable and installs everywhere.
$NonCopilotSkills = @('skill-comply')

# Per-destination manifest file name (see Remove-StaleInstalled below) recording
# exactly what this repo installed there last time, so a stale prune only ever
# touches a name it previously recorded, never one it never installed.
$ManifestName = '.plan-and-track-manifest'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Usage {
  [Console]::Error.WriteLine("Usage: install.ps1 {claude|copilot|codex|all}")
  exit 1
}

# All three harnesses wire hooks that shell out to `node <script>.js` at
# runtime, so check once up front and fail before writing anything, rather
# than letting a missing node surface later as a silent hook failure.
function Confirm-Node {
  if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    [Console]::Error.WriteLine("error: node is required (winget install OpenJS.NodeJS.LTS, or see https://nodejs.org)")
    exit 1
  }
}

# Write $content to a fresh temp file (UTF-8, no BOM) and return its path.
function New-TempFileWith([string]$content) {
  $tmp = [System.IO.Path]::GetTempFileName()
  [System.IO.File]::WriteAllText($tmp, $content, $Utf8NoBom)
  return $tmp
}

# Byte-for-byte file comparison (the cmp -s install.sh uses).
function Test-FilesEqual($a, $b) {
  if (-not (Test-Path -LiteralPath $a) -or -not (Test-Path -LiteralPath $b)) { return $false }
  $ba = [System.IO.File]::ReadAllBytes($a)
  $bb = [System.IO.File]::ReadAllBytes($b)
  if ($ba.Length -ne $bb.Length) { return $false }
  for ($i = 0; $i -lt $ba.Length; $i++) { if ($ba[$i] -ne $bb[$i]) { return $false } }
  return $true
}

# Display form of a JSON value for console output: lowercase booleans (to match
# jq) and render an absent value as "unset".
function Format-Val($v) {
  if ($null -eq $v) { return 'unset' }
  if ($v -is [bool]) { return $v.ToString().ToLowerInvariant() }
  return "$v"
}

# Merge a directory tree ($src) into $dst, overwriting matching files but never
# removing files whose source was deleted (the `cp -R` semantics install.sh
# relies on). Reliable across PowerShell versions, unlike Copy-Item -Recurse
# into an existing folder.
function Copy-Tree($src, $dst) {
  New-Item -ItemType Directory -Force -Path $dst | Out-Null
  foreach ($item in Get-ChildItem -LiteralPath $src -Recurse -Force) {
    $rel = $item.FullName.Substring($src.Length + 1)
    $target = Join-Path $dst $rel
    if ($item.PSIsContainer) {
      New-Item -ItemType Directory -Force -Path $target | Out-Null
    } else {
      New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
      Copy-Item -LiteralPath $item.FullName -Destination $target -Force
    }
  }
}

# Write a temp file back to $file, preserving a symlink at $file instead of
# replacing it (config files are often symlinked from a dotfiles repo). When
# $file is a reparse point we write THROUGH it (byte-write the target, keeping
# the link); otherwise we move for atomicity.
function Write-Back($tmp, $file) {
  $item = Get-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
  if ($item -and (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
    [System.IO.File]::WriteAllBytes($file, [System.IO.File]::ReadAllBytes($tmp))
    Remove-Item -LiteralPath $tmp -Force
  } else {
    Move-Item -LiteralPath $tmp -Destination $file -Force
  }
}

# Copy the portable skills (every skills/*/ dir except the non-Copilot ones) into
# $dest, so a new skill is picked up on re-install with no edit here.
function Copy-Skills($dest) {
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $names = @()
  foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $RepoDir 'skills') -Directory) {
    if ($NonCopilotSkills -contains $dir.Name) { continue }
    Copy-Tree $dir.FullName (Join-Path $dest $dir.Name)
    $names += $dir.Name
  }
  Write-Host "  skills          -> $dest/{$($names -join ',')}"
}

# Claude-only subagent definitions (agents/*.md), overwritten each install so the
# repo stays the source of truth. No-op if the repo has no agents/ dir.
function Copy-Agents($dest) {
  $agentsDir = Join-Path $RepoDir 'agents'
  if (-not (Test-Path -LiteralPath $agentsDir)) { return }
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $names = @()
  foreach ($f in Get-ChildItem -LiteralPath $agentsDir -Filter '*.md' -File) {
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $dest $f.Name) -Force
    $names += $f.BaseName
  }
  if ($names.Count -gt 0) { Write-Host "  agents          -> $dest/{$($names -join ',')} (Claude-only)" }
}

# Newline-separated skill dir basenames. scope=all lists every skills/*/;
# scope=portable skips the non-Copilot ones. Mirrors Copy-Skills' loop.
function Get-SkillNames($scope) {
  $names = @()
  foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $RepoDir 'skills') -Directory) {
    if ($scope -eq 'portable' -and $NonCopilotSkills -contains $dir.Name) { continue }
    $names += $dir.Name
  }
  return $names
}

# Installed agent filenames for extension $ext (md|toml). Empty when the repo
# has no agents/ dir.
function Get-AgentNames($ext) {
  $agentsDir = Join-Path $RepoDir 'agents'
  if (-not (Test-Path -LiteralPath $agentsDir)) { return @() }
  $names = @()
  foreach ($f in Get-ChildItem -LiteralPath $agentsDir -Filter '*.md' -File) {
    $names += "$($f.BaseName).$ext"
  }
  return $names
}

# Remove repo-owned installed copies whose source left the repo, tracked by a
# per-dest manifest. Quarantines into a dot-attic rather than deleting: the
# manifest tracks NAME ownership, and a user could have installed their own
# content at a name this repo used to own, which git cannot restore. A failed
# prune warns and continues; it must never abort an install whose copies
# already succeeded. A failed quarantine also drops that entry from the
# rewritten manifest, so the item is never re-pruned: errs toward keeping
# content. Rails confine deletion to direct children. A reparse
# point (junction/symlink) is deleted rather than quarantined: PS 5.1's
# Move-Item on a junction is unreliable and can follow into the target, so we
# remove only the link (the target's real data is never touched).
function Remove-StaleInstalled($dest, $expected) {
  $expected = @($expected)
  $manifest = Join-Path $dest $ManifestName
  $attic = Join-Path $dest '.plan-and-track-pruned'
  if (-not (Test-Path -LiteralPath $dest)) { return }
  # A reparse-pointed manifest or attic would redirect our rewrite/quarantine at
  # an external target, so refuse the whole prune for this dest and leave state
  # untouched: the confinement guarantee outranks pruning one anomalous dir.
  $manifestItem = Get-Item -LiteralPath $manifest -Force -ErrorAction SilentlyContinue
  if ($manifestItem -and (($manifestItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
    [Console]::Error.WriteLine("  warn            -> $manifest is a reparse point; skipping prune for $dest")
    return
  }
  $atticItem = Get-Item -LiteralPath $attic -Force -ErrorAction SilentlyContinue
  if ($atticItem -and (($atticItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)) {
    [Console]::Error.WriteLine("  warn            -> $attic is a reparse point; skipping prune for $dest")
    return
  }
  if (Test-Path -LiteralPath $manifest) {
    $lines = @(Get-Content -LiteralPath $manifest)
    foreach ($line in $lines) {
      $entry = $line.TrimEnd("`r")
      if ($entry -eq '' -or $entry.StartsWith('#') -or $entry.Contains('/') -or $entry.Contains('\') -or $entry.StartsWith('.')) { continue }
      # -contains is case-insensitive, deliberately matching install.sh's grep -qixF: a case-only
      # rename on a case-insensitive filesystem must not false-prune.
      if ($expected -contains $entry) { continue }
      $child = Join-Path $dest $entry
      $item = Get-Item -LiteralPath $child -Force -ErrorAction SilentlyContinue
      if (-not $item) { continue }
      try {
        New-Item -ItemType Directory -Force -Path $attic | Out-Null
        $isReparse = ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
        if ($isReparse) {
          $item.Delete()
          Write-Host "  pruned          -> $dest/$entry (repo source removed; link removed)"
        } else {
          $quarantinePath = Join-Path $attic $entry
          # Known limitation: PS 5.1 Remove-Item -Recurse can follow a junction nested INSIDE this
          # previously quarantined content (bash rm -rf does not). Accepted: only reachable by
          # re-pruning repossessed content that carries an internal junction.
          if (Test-Path -LiteralPath $quarantinePath) { Remove-Item -LiteralPath $quarantinePath -Recurse -Force }
          Move-Item -LiteralPath $child -Destination $quarantinePath -Force
          Write-Host "  pruned          -> $dest/$entry (repo source removed; quarantined)"
        }
      } catch {
        [Console]::Error.WriteLine("  warn            -> could not prune $dest/$entry; left in place")
      }
    }
  }
  # Atomic, fail-open rewrite: a sibling temp renamed over the manifest, so a
  # partial or failed write warns instead of aborting the installer (Stop).
  $content = "# plan-and-track manifest v1`n" + (($expected -join "`n"))
  if (-not $content.EndsWith("`n")) { $content += "`n" }
  try {
    $tmp = "$manifest.tmp"
    [System.IO.File]::WriteAllText($tmp, $content, $Utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $manifest -Force
  } catch {
    Remove-Item -LiteralPath "$manifest.tmp" -Force -ErrorAction SilentlyContinue
    [Console]::Error.WriteLine("  warn            -> could not rewrite $manifest")
  }
}

# Decode a double-quoted frontmatter value's inner text ($inner) in one
# left-to-right char loop (never sequential -replace calls, which would
# mis-handle a backslash immediately before a quote). Only \" and \\ are
# legitimate escapes here; anything else throws, naming $file, $key, and the
# offending escape, so a value this decoder can't handle aborts the install
# instead of installing a silently corrupted rendered value into two harnesses.
function ConvertTo-DecodedDoubleQuoted($file, $key, $inner) {
  $n = $inner.Length
  $out = New-Object System.Text.StringBuilder
  $i = 0
  while ($i -lt $n) {
    $c = $inner[$i]
    if ($c -eq '\') {
      $nc = if ($i + 1 -lt $n) { $inner[$i + 1] } else { $null }
      if ($nc -eq '"' -or $nc -eq '\') {
        [void]$out.Append($nc)
        $i += 2
      } else {
        $shown = if ($null -eq $nc) { '<end>' } else { $nc }
        throw "error: ${file}: unhandled escape \$shown in $key frontmatter value"
      }
    } else {
      [void]$out.Append($c)
      $i++
    }
  }
  return $out.ToString()
}

# Read a single-line frontmatter value for $key out of $file's YAML
# frontmatter block (between the first and second `---` line). Matches a line
# starting with "<key>: " and, when the value's first and last characters are
# the same quote and it's at least 2 characters long, strips that matched
# quote pair and decodes its escapes: '' for single-quoted, \" and \\ for
# double-quoted (via ConvertTo-DecodedDoubleQuoted's left-to-right pass). An
# unquoted or unbalanced value is returned byte-verbatim. Doesn't handle
# multi-line YAML blocks or nested keys; every agents/*.md field this repo
# reads is a single physical line, so that's not a real limitation here.
# Returns '' when not found.
function Get-AgentFrontmatterField($file, $key) {
  $prefix = "$key`: "
  $fm = 0
  foreach ($line in [System.IO.File]::ReadAllLines($file)) {
    if ($line -match '^---\s*$') { $fm++; continue }
    if ($fm -ne 1) { continue }
    if ($line.StartsWith($prefix)) {
      $val = $line.Substring($prefix.Length)
      $n = $val.Length
      if ($n -ge 2 -and $val[0] -eq $val[$n - 1] -and ($val[0] -eq '"' -or $val[0] -eq "'")) {
        $quote = $val[0]
        $inner = $val.Substring(1, $n - 2)
        if ($quote -eq "'") {
          return $inner -replace "''", "'"
        } else {
          return (ConvertTo-DecodedDoubleQuoted $file $key $inner)
        }
      }
      return $val
    }
  }
  return ''
}

# Everything in $file after the closing `---` of its frontmatter block, with
# exactly one leading blank line stripped (agents/*.md all have one, matching
# the file body-vs-frontmatter separation the Codex TOML render needs raw).
function Get-AgentBody($file) {
  $fm = 0; $started = $false
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in [System.IO.File]::ReadAllLines($file)) {
    if ($line -match '^---\s*$') { $fm++; continue }
    if ($fm -lt 2) { continue }
    if (-not $started) {
      $started = $true
      if ($line -eq '') { continue }
    }
    $out.Add($line)
  }
  return ($out -join "`n")
}

# Escape a string for embedding in a basic double-quoted TOML string
# (backslashes first, then double quotes, so an escaped quote isn't
# re-escaped).
function ConvertTo-TomlEscaped($s) {
  return $s.Replace('\', '\\').Replace('"', '\"')
}

# Translate the Claude source-model tiers used by agents/*.md to the pinned
# Codex model catalog. Unknown tiers fail loudly rather than silently
# inheriting the parent session's model.
function ConvertTo-CodexModel($sourceModel) {
  switch ($sourceModel) {
    'fable' { return 'gpt-6-astra' }
    'opus' { return 'gpt-5.6-sol' }
    'sonnet' { return 'gpt-5.6-terra' }
    'haiku' { return 'gpt-5.6-luna' }
    default { throw "error: unknown Claude agent model tier '$sourceModel'" }
  }
}

# Render one agents/*.md source into Codex-native TOML agent text. model and
# model_reasoning_effort translate directly from the source agent's model tier
# and effort. developer_instructions uses a TOML literal triple-single-quoted
# string so the body needs no escaping; same documented tradeoff
# Set-TomlDefault takes on TOML string handling above, and none of this repo's
# agent bodies contain a literal ''' to break it.
function ConvertTo-CodexAgentToml($src) {
  $name = Get-AgentFrontmatterField $src 'name'
  $description = Get-AgentFrontmatterField $src 'description'
  $model = ConvertTo-CodexModel (Get-AgentFrontmatterField $src 'model')
  $effort = Get-AgentFrontmatterField $src 'effort'
  $tools = Get-AgentFrontmatterField $src 'tools'
  $sandboxMode = if ($tools -match 'Edit|Write') { 'workspace-write' } else { 'read-only' }
  $body = Get-AgentBody $src
  $lines = @(
    "name = `"$(ConvertTo-TomlEscaped $name)`"",
    "description = `"$(ConvertTo-TomlEscaped $description)`"",
    "model = `"$model`"",
    "model_reasoning_effort = `"$effort`"",
    "sandbox_mode = `"$sandboxMode`"",
    "developer_instructions = '''",
    $body,
    "'''"
  )
  return ($lines -join "`n") + "`n"
}

# Codex-native mirror of Copy-Agents: same source (agents/*.md), rendered into
# Codex's one-TOML-file-per-agent format at $dest/<name>.toml instead of
# copied verbatim, since Codex has no Claude-style Markdown subagent file.
# Every agents/*.md is rendered, so adding one needs no edit here. No-op if
# the repo has no agents/ dir.
function Copy-CodexAgents($dest) {
  $agentsDir = Join-Path $RepoDir 'agents'
  if (-not (Test-Path -LiteralPath $agentsDir)) { return }
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $names = @()
  foreach ($f in Get-ChildItem -LiteralPath $agentsDir -Filter '*.md' -File) {
    $toml = ConvertTo-CodexAgentToml $f.FullName
    [System.IO.File]::WriteAllText((Join-Path $dest "$($f.BaseName).toml"), $toml, $Utf8NoBom)
    $names += $f.BaseName
  }
  if ($names.Count -gt 0) { Write-Host "  agents (codex)  -> $dest/{$($names -join ',')}" }
}

# Map $tools, a comma-separated agents/*.md "tools:" frontmatter value (e.g.
# "Read, Grep, Glob"), to Copilot's own tool-alias vocabulary via the closed
# alias table (Read->read, Grep/Glob->search, Edit/Write/MultiEdit->edit,
# Bash->execute, WebFetch/WebSearch->web), deduped in first-occurrence order.
# An unknown source tool name is warned to stderr and dropped, never aborts.
# Returns the comma-space-joined, double-quoted elements for a YAML flow
# array ($src is only used to name the source file in the warning).
function ConvertTo-CopilotTools($src, $tools) {
  $seen = @()
  $out = @()
  foreach ($raw in $tools -split ',') {
    $t = $raw.Trim()
    if ($t -eq '') { continue }
    if ($t -eq 'Read') { $alias = 'read' }
    elseif ($t -eq 'Grep' -or $t -eq 'Glob') { $alias = 'search' }
    elseif ($t -eq 'Edit' -or $t -eq 'Write' -or $t -eq 'MultiEdit') { $alias = 'edit' }
    elseif ($t -eq 'Bash') { $alias = 'execute' }
    elseif ($t -eq 'WebFetch' -or $t -eq 'WebSearch') { $alias = 'web' }
    else {
      [Console]::Error.WriteLine("  warn            -> ${src}: unknown tool '$t'; dropped from Copilot render")
      continue
    }
    if ($seen -contains $alias) { continue }
    $seen += $alias
    $out += "`"$alias`""
  }
  return ($out -join ', ')
}

# Render one agents/*.md source into a Copilot-native agent file's text, per
# the GA custom-agents doc's own example frontmatter shape. Copilot keeps model
# UNSET (no Claude-to-Copilot model translation), and effort is dropped entirely
# (Copilot's agent frontmatter has no effort field). tools renders as a YAML
# flow array of double-quoted aliases via ConvertTo-CopilotTools.
function ConvertTo-CopilotAgentMd($src) {
  $name = Get-AgentFrontmatterField $src 'name'
  $description = Get-AgentFrontmatterField $src 'description'
  # Nesting the extractor inside the ConvertTo-CopilotTools argument is safe
  # here: Get-AgentFrontmatterField's throw is a terminating error that unwinds
  # through the call, so the abort still reaches the caller. install.sh's twin
  # must NOT be nested this way, because set -e only sees the outer command's
  # status there; the two shapes differ on purpose, so don't reconcile them.
  $tools = ConvertTo-CopilotTools $src (Get-AgentFrontmatterField $src 'tools')
  $body = Get-AgentBody $src
  $lines = @(
    "---",
    "name: $name",
    "description: `"$(ConvertTo-TomlEscaped $description)`"",
    "tools: [$tools]",
    "---",
    "",
    $body
  )
  return ($lines -join "`n") + "`n"
}

# Copilot-native mirror of Copy-CodexAgents: same source (agents/*.md),
# rendered into Copilot's one-agent-file-per-agent format at
# $dest/<name>.agent.md instead of TOML, since Copilot has no Claude-style
# Markdown subagent file either. Every agents/*.md is rendered, so adding one
# needs no edit here. No-op if the repo has no agents/ dir.
function Copy-CopilotAgents($dest) {
  $agentsDir = Join-Path $RepoDir 'agents'
  if (-not (Test-Path -LiteralPath $agentsDir)) { return }
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $names = @()
  foreach ($f in Get-ChildItem -LiteralPath $agentsDir -Filter '*.md' -File) {
    $md = ConvertTo-CopilotAgentMd $f.FullName
    [System.IO.File]::WriteAllText((Join-Path $dest "$($f.BaseName).agent.md"), $md, $Utf8NoBom)
    $names += $f.BaseName
  }
  if ($names.Count -gt 0) { Write-Host "  agents (copilot)-> $dest/{$($names -join ',')}" }
}

# Render a hook wiring template to text, replacing __SCRIPTS__ with the resolved
# absolute scripts dir. Mirrors install.sh render_hook; $scriptsDir is
# forward-slashed by the caller (node accepts forward slashes on Windows too, and
# it avoids JSON backslash escaping).
function Get-RenderedHook($template, $scriptsDir) {
  return ([System.IO.File]::ReadAllText($template)).Replace('__SCRIPTS__', $scriptsDir)
}

# Set a repo-owned JSON default in a settings file, overwriting on every install
# so a re-run re-asserts the intended value. With PT_KEEP_MODEL=1 this reverts to
# set-if-absent. $value is a native value ('opus', $true).
function Set-JsonDefault($file, $key, $value, $label) {
  $json = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json
  $has = ($json.PSObject.Properties.Name -contains $key)
  if ($env:PT_KEEP_MODEL -eq '1' -and $has) {
    Write-Host ("  {0,-16}-- PT_KEEP_MODEL=1; kept {1}={2}" -f $label, $key, (Format-Val $json.$key))
    return
  }
  $prev = if ($has) { $json.$key } else { $null }
  if ($has) { $json.$key = $value }
  else { $json | Add-Member -NotePropertyName $key -NotePropertyValue $value -Force }
  $tmp = New-TempFileWith (ConvertTo-Json -InputObject $json -Depth 100)
  Write-Back $tmp $file
  Write-Host ("  {0,-16}-> {1}={2} (was: {3})" -f $label, $key, (Format-Val $value), (Format-Val $prev))
}

# Set a repo-owned JSON default at a nested path, overwriting on every install so a
# re-run re-asserts the intended value. $path is a string array of property names
# (e.g. @('permissions','defaultMode')), walked one segment at a time as data, never
# string-interpolated into an expression, so a key containing an '@' or a '-' (e.g.
# "frontend-design@claude-plugins-official") can never be reinterpreted. Missing
# intermediate objects are created as needed. Not gated by PT_KEEP_MODEL unless
# -Keep is passed: then, with PT_KEEP_MODEL=1, a path that already holds a
# non-null value is kept and an absent one still gets the default.
function Set-JsonPath($file, $path, $value, $label, [switch]$Keep) {
  $json = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json
  $node = $json
  $found = $true
  foreach ($key in $path) {
    if ($null -eq $node -or -not ($node.PSObject.Properties.Name -contains $key)) {
      $found = $false
      break
    }
    $node = $node.$key
  }
  $prev = if ($found) { $node } else { $null }
  if ($Keep -and $env:PT_KEEP_MODEL -eq '1' -and $null -ne $prev) {
    Write-Host ("  {0,-16}-- PT_KEEP_MODEL=1; kept {1}={2}" -f $label, ($path -join '.'), (Format-Val $prev))
    return
  }

  $node = $json
  for ($i = 0; $i -lt $path.Count - 1; $i++) {
    $key = $path[$i]
    # A null intermediate counts as absent, matching jq's setpath, which
    # replaces a null with an object instead of failing. Without this the
    # Add-Member below binds a null InputObject and aborts the install.
    if (-not ($node.PSObject.Properties.Name -contains $key) -or $null -eq $node.$key) {
      $node | Add-Member -NotePropertyName $key -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
    $node = $node.$key
  }
  $lastKey = $path[$path.Count - 1]
  if ($node.PSObject.Properties.Name -contains $lastKey) { $node.$lastKey = $value }
  else { $node | Add-Member -NotePropertyName $lastKey -NotePropertyValue $value -Force }

  $tmp = New-TempFileWith (ConvertTo-Json -InputObject $json -Depth 100)
  Write-Back $tmp $file
  Write-Host ("  {0,-16}-> {1}={2} (was: {3})" -f $label, ($path -join '.'), (Format-Val $value), (Format-Val $prev))
}

# Append a string to a JSON array at a nested path if it is not there yet,
# keeping the existing entries. A missing or null array is created.
function Add-JsonArrayItem($file, $path, $value, $label) {
  $json = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json
  $node = $json
  for ($i = 0; $i -lt $path.Count - 1; $i++) {
    $key = $path[$i]
    if (-not ($node.PSObject.Properties.Name -contains $key) -or $null -eq $node.$key) {
      $node | Add-Member -NotePropertyName $key -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
    $node = $node.$key
  }
  $lastKey = $path[$path.Count - 1]
  $items = @()
  if ($node.PSObject.Properties.Name -contains $lastKey -and $null -ne $node.$lastKey) { $items = @($node.$lastKey) }
  if ($items -ccontains $value) {
    Write-Host ("  {0,-16}-- already has {1}" -f $label, $value)
    return
  }
  $node | Add-Member -NotePropertyName $lastKey -NotePropertyValue ([object[]]($items + $value)) -Force

  $tmp = New-TempFileWith (ConvertTo-Json -InputObject $json -Depth 100)
  Write-Back $tmp $file
  Write-Host ("  {0,-16}-> added {1}" -f $label, $value)
}

# Set a top-level (root-table) TOML `key = "value"`, overwriting on every install.
# Line-based scan of the ROOT table (lines before the first [section]); a
# same-named key inside a [section] is never touched. Absent key is PREPENDED as
# the first line; a present root key is replaced in place. Same documented limit
# as install.sh: a root-region multiline ("""...""") value whose interior looks
# like `key =` or `[section]` could fool it. Codex config.toml has no such strings.
function Set-TomlDefault($file, $key, $val) {
  $dir = Split-Path -Parent $file
  if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  if (-not (Test-Path -LiteralPath $file)) { [System.IO.File]::WriteAllText($file, '', $Utf8NoBom) }
  $lines = @([System.IO.File]::ReadAllLines($file))
  $keyRe = '^\s*' + [regex]::Escape($key) + '\s*='
  $base = Split-Path -Leaf $file

  $seen = $false; $found = $false
  foreach ($line in $lines) {
    if ($seen) { continue }
    if ($line -match '^\s*\[') { $seen = $true; continue }
    if ($line -match $keyRe) { $found = $true }
  }

  if ($found) {
    $seen = $false; $done = $false
    $out = foreach ($line in $lines) {
      if (-not $seen -and $line -match '^\s*\[') { $seen = $true }
      if (-not $done -and -not $seen -and $line -match $keyRe) {
        $done = $true
        "$key = `"$val`""
      } else { $line }
    }
    $tmp = New-TempFileWith ((@($out) -join "`n") + "`n")
    Write-Back $tmp $file
    Write-Host "  plan-mode effort-> $key = `"$val`" set in $base"
  } else {
    $body = if ($lines.Count -gt 0) { (($lines -join "`n") + "`n") } else { '' }
    $tmp = New-TempFileWith ("$key = `"$val`"`n" + $body)
    Write-Back $tmp $file
    Write-Host "  plan-mode effort-> $key = `"$val`" prepended in $base"
  }
}

# Ensure the user's *global* git excludes file ignores the per-project
# .tasks/ scratch folder the plan-and-track and
# capture-lesson skills create in whatever repo they run in (not just this
# one). No-op if git isn't installed: gh has no gitignore concept of its own.
# Respects an existing core.excludesfile instead of assuming
# ~/.gitignore_global, since git only honors whatever that setting points to.
function Install-GlobalGitignore {
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "Global gitignore (skipped: git not found)"
    return
  }
  Write-Host "Global gitignore"
  $target = (git config --global --path core.excludesfile 2>$null)
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($target)) {
    $target = Join-Path $HomeDir '.gitignore_global'
    git config --global core.excludesfile $target | Out-Null
    if ($LASTEXITCODE -ne 0) {
      Write-Host "  core.excludesfile -> failed to set, skipping"
      return
    }
    Write-Host "  core.excludesfile -> $target (was unset)"
  } else {
    Write-Host "  core.excludesfile -> $target (existing)"
  }
  $dir = Split-Path -Parent $target
  if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  if (-not (Test-Path -LiteralPath $target)) { [System.IO.File]::WriteAllText($target, '', $Utf8NoBom) }
  $content = [System.IO.File]::ReadAllText($target)
  $lines = @([System.IO.File]::ReadAllLines($target))
  $added = @($('.tasks/') | Where-Object { $lines -cnotcontains $_ })
  if ($added.Count -gt 0) {
    if ($content.Length -gt 0 -and -not $content.EndsWith("`n")) {
      Add-Content -LiteralPath $target -Value ''
    }
    foreach ($entry in $added) { Add-Content -LiteralPath $target -Value $entry }
    Write-Host "  entries         -> added $($added -join ', ') to $target"
  } else {
    Write-Host "  entries         -- already present in $target"
  }
}

function Install-Digest($dest) {
  $dir = Split-Path -Parent $dest
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $src = Join-Path $RepoDir 'rules/core-rules.md'
  if ((Test-Path -LiteralPath $dest) -and -not (Test-FilesEqual $src $dest)) {
    Copy-Item -LiteralPath $dest -Destination "$dest.bak" -Force
    Write-Host "  (existing digest differed; backed up to $dest.bak)"
  }
  Copy-Item -LiteralPath $src -Destination $dest -Force
  Write-Host "  rules digest    -> $dest"
}

function Install-Instructions($dest) {
  $dir = Split-Path -Parent $dest
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $srcLines = [System.IO.File]::ReadAllLines((Join-Path $RepoDir 'rules/agent-guidelines.md'))
  if (-not (Test-Path -LiteralPath $dest)) {
    $out = @($MarkBegin) + $srcLines + @($MarkEnd)
    [System.IO.File]::WriteAllText($dest, (($out -join "`n") + "`n"), $Utf8NoBom)
    Write-Host "  instructions    -> $dest"
    return
  }
  $destText = [System.IO.File]::ReadAllText($dest)
  if ($destText.Contains($MarkBeginPrefix)) {
    $destLines = [System.IO.File]::ReadAllLines($dest)
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in $destLines) {
      if ($line.StartsWith($MarkBeginPrefix)) {
        $out.Add($MarkBegin)
        foreach ($s in $srcLines) { $out.Add($s) }
        $skip = $true
        continue
      }
      if ($line -eq $MarkEnd) { $skip = $false }
      if (-not $skip) { $out.Add($line) }
    }
    # install.sh uses a plain mv here (not write_back); mirror that.
    [System.IO.File]::WriteAllText($dest, (($out -join "`n") + "`n"), $Utf8NoBom)
    Write-Host "  instructions    -> managed block updated in $dest (content outside markers untouched)"
  } else {
    Write-Host "  instructions    -- $dest exists without managed markers; NOT modified. Move the shared section into a '$MarkBegin' ... '$MarkEnd' block to make it updatable."
  }
}

# Merge one hook wiring template's <event> array into a Claude/Codex settings
# file (the jq --slurpfile append install.sh does, in native PowerShell JSON).
function Merge-HookInto($settingsFile, $eventName, $template, $scriptsDir) {
  $settings = [System.IO.File]::ReadAllText($settingsFile) | ConvertFrom-Json
  $tpl = Get-RenderedHook $template $scriptsDir | ConvertFrom-Json
  if (-not ($settings.PSObject.Properties.Name -contains 'hooks') -or $null -eq $settings.hooks) {
    $settings | Add-Member -NotePropertyName 'hooks' -NotePropertyValue ([PSCustomObject]@{}) -Force
  }
  $existing = @()
  if ($settings.hooks.PSObject.Properties.Name -contains $eventName) {
    $existing = @($settings.hooks.$eventName)
  }
  $merged = @($existing + @($tpl.hooks.$eventName))
  if ($settings.hooks.PSObject.Properties.Name -contains $eventName) {
    $settings.hooks.$eventName = $merged
  } else {
    $settings.hooks | Add-Member -NotePropertyName $eventName -NotePropertyValue $merged -Force
  }
  $tmp = New-TempFileWith (ConvertTo-Json -InputObject $settings -Depth 100)
  Write-Back $tmp $settingsFile
}

# Install a repo-owned Copilot hook file: render the template, back up a differing
# existing file to *.bak, then overwrite. Compares against the RENDERED template
# (paths already substituted), not the raw template.
function Install-RenderedHookFile($template, $dest, $scriptsDir, $label) {
  $tmp = New-TempFileWith (Get-RenderedHook $template $scriptsDir)
  if ((Test-Path -LiteralPath $dest) -and -not (Test-FilesEqual $tmp $dest)) {
    Copy-Item -LiteralPath $dest -Destination "$dest.bak" -Force
    Write-Host "  ($label differed; backed up to $dest.bak)"
  }
  Copy-Item -LiteralPath $tmp -Destination $dest -Force
  Remove-Item -LiteralPath $tmp -Force
}

function Install-Claude {
  Write-Host "Claude Code (user scope: ~/.claude)"
  $base = Join-Path $HomeDir '.claude'
  $scripts = Join-Path $base 'scripts'
  Copy-Skills (Join-Path $base 'skills')
  foreach ($s in $NonCopilotSkills) {
    Copy-Tree (Join-Path (Join-Path $RepoDir 'skills') $s) (Join-Path (Join-Path $base 'skills') $s)
    Write-Host "  skill (non-Copilot) -> ~/.claude/skills/$s"
  }
  Remove-StaleInstalled (Join-Path $base 'skills') (Get-SkillNames 'all')
  Copy-Agents (Join-Path $base 'agents')
  Remove-StaleInstalled (Join-Path $base 'agents') (Get-AgentNames 'md')
  Install-Digest (Join-Path $base 'core-rules.md')
  Install-Instructions (Join-Path $base 'CLAUDE.md')

  New-Item -ItemType Directory -Force -Path $scripts | Out-Null
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/core-rules-digest.js') -Destination (Join-Path $scripts 'core-rules-digest.js') -Force
  Write-Host "  digest script   -> ~/.claude/scripts/core-rules-digest.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/claude/suggest-compact.js') -Destination (Join-Path $scripts 'suggest-compact.js') -Force
  Write-Host "  compact script  -> ~/.claude/scripts/suggest-compact.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/delivery-gate.js') -Destination (Join-Path $scripts 'delivery-gate.js') -Force
  Write-Host "  delivery script -> ~/.claude/scripts/delivery-gate.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/gateguard.js') -Destination (Join-Path $scripts 'gateguard.js') -Force
  Write-Host "  gateguard script-> ~/.claude/scripts/gateguard.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/git-guard.js') -Destination (Join-Path $scripts 'git-guard.js') -Force
  Write-Host "  git-guard script-> ~/.claude/scripts/git-guard.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/claude/plan-gate.js') -Destination (Join-Path $scripts 'plan-gate.js') -Force
  Write-Host "  plan-gate script-> ~/.claude/scripts/plan-gate.js"

  $settings = Join-Path $base 'settings.json'
  New-Item -ItemType Directory -Force -Path $base | Out-Null
  if (-not (Test-Path -LiteralPath $settings)) { [System.IO.File]::WriteAllText($settings, '{}', $Utf8NoBom) }
  # Repo-owned model defaults, re-asserted on every install (PT_KEEP_MODEL=1 keeps
  # an existing per-machine choice): opus runs Opus in every mode;
  # switchModelsOnFlag=true lets Claude Code switch to another model when
  # a message is flagged by safety measures, instead of pausing the session. See
  # https://code.claude.com/docs/en/model-config and
  # https://code.claude.com/docs/en/settings-reference#switchmodelsonflag.
  Set-JsonDefault $settings 'model' 'opus' 'model default'
  Set-JsonDefault $settings 'switchModelsOnFlag' $true 'safety-switch'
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
  Set-JsonPath $settings @('modelSettings', 'opus', 'effortLevel') 'medium' 'opus effort' -Keep
  # Repo-owned Opus auto-compact window, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): Claude Code 2.1.334 moved Opus's default
  # auto-compact threshold to about 400K tokens, so this entry holds compaction at the
  # full 1M window. See
  # https://code.claude.com/docs/en/settings-reference#modelsettings (needs Claude
  # Code v2.1.288 or later). Keyed by the opus alias like the effort entry above; a
  # window saved with /autocompact or /config lands under the model ID and outranks
  # this entry.
  Set-JsonPath $settings @('modelSettings', 'opus', 'autoCompactWindow') 1000000 'opus compact' -Keep
  # Repo-owned output-style default, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): Concise trims narration in responses.
  # Requires Claude Code v2.1.237 or later; installing over an older CLI leaves
  # the key set but the style unrecognized until the CLI is upgraded.
  Set-JsonDefault $settings 'outputStyle' 'Concise' 'output style'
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
  Set-JsonDefault $settings 'enableArtifact' $false 'artifact toggle'
  # Repo-owned auto-background limit, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): a foreground shell command still running
  # after 30 seconds moves to the background, so a slow one doesn't hold up the
  # session. Unset, it runs in the foreground until its own timeout. The value is a
  # string because env entries are. See https://code.claude.com/docs/en/env-vars.
  Set-JsonPath $settings @('env', 'CLAUDE_CODE_AUTO_BACKGROUND_TIMEOUT_MS') '30000' 'auto-background' -Keep
  # Repo-owned plugin disable, re-asserted on every install: this repo ships its
  # own frontend-design skill, and the frontend-design@claude-plugins-official
  # plugin bundles a second skill of the same name, a routing collision.
  Set-JsonPath $settings @('enabledPlugins', 'frontend-design@claude-plugins-official') $false 'plugin disable'
  # Repo-owned attribution block, re-asserted on every install: this repo's
  # no-AI-self-attribution rule made mechanical, since the deprecated
  # includeCoAuthoredBy covers only the co-author trailer and PR text, not the
  # session link. See https://code.claude.com/docs/en/settings-reference#attribution.
  Set-JsonPath $settings @('attribution', 'commit') '' 'attribution'
  Set-JsonPath $settings @('attribution', 'pr') '' 'attribution'
  Set-JsonPath $settings @('attribution', 'sessionUrl') $false 'attribution'
  # Repo-owned deny rule, added on every install: add_repo prompts even under
  # bypassPermissions, where allow rules have no effect, and local sessions reach
  # GitHub through git and gh. docs/installers.md has the details.
  Add-JsonArrayItem $settings @('permissions', 'deny') 'mcp__claude-code-remote__add_repo' 'deny rule'
  # Bypass posture is opt-in only (PT_BYPASS_PERMISSIONS=1): a bare install must
  # never silently stop a stranger's sessions from asking before tool calls.
  if ($env:PT_BYPASS_PERMISSIONS -eq '1') {
    Set-JsonPath $settings @('permissions', 'defaultMode') 'bypassPermissions' 'permission mode'
    Set-JsonPath $settings @('skipDangerousModePermissionPrompt') $true 'dangerous skip'
  } else {
    Write-Host ("  {0,-16}-- PT_BYPASS_PERMISSIONS not set; posture left alone" -f 'permission mode')
  }

  $scriptsFwd = $scripts.Replace('\', '/')
  $raw = [System.IO.File]::ReadAllText($settings)
  if ($raw.Contains('core-rules')) {
    Write-Host "  digest hook     -- already present in settings.json"
  } else {
    Merge-HookInto $settings 'UserPromptSubmit' (Join-Path $RepoDir 'hooks/claude/settings-hooks.json') $scriptsFwd
    Write-Host "  digest hook     -> merged into settings.json (UserPromptSubmit)"
  }
  if ($raw.Contains('suggest-compact')) {
    Write-Host "  compact hook    -- already present in settings.json"
  } else {
    Merge-HookInto $settings 'PreToolUse' (Join-Path $RepoDir 'hooks/claude/pretooluse-compact.json') $scriptsFwd
    Write-Host "  compact hook    -> merged into settings.json (PreToolUse, all tools)"
  }
  if ($raw.Contains('delivery-gate')) {
    Write-Host "  delivery hook   -- already present in settings.json"
  } else {
    Merge-HookInto $settings 'Stop' (Join-Path $RepoDir 'hooks/claude/stop-delivery-gate.json') $scriptsFwd
    Write-Host "  delivery hook   -> merged into settings.json (Stop; warn-only, DELIVERY_GATE_BLOCK=1 to enforce)"
  }
  if ($raw.Contains('gateguard')) {
    Write-Host "  gateguard hook  -- already present in settings.json"
  } else {
    Merge-HookInto $settings 'PreToolUse' (Join-Path $RepoDir 'hooks/claude/pretooluse-gateguard.json') $scriptsFwd
    Write-Host "  gateguard hook  -> merged into settings.json (PreToolUse on edits; GATEGUARD_DISABLED=1 to turn off)"
  }
  # Per-entry check (matcher + command, not the coarse $raw.Contains('git-guard')
  # this repo already moved plan-gate off of below): a whole-file substring
  # check would be fooled by any other occurrence of 'git-guard' in the file,
  # for example a user permission-allowlist entry naming the script path, and
  # silently leave the actual hook entry missing after it was deleted.
  $gitGuardCommand = "node `"$scriptsFwd/git-guard.js`""
  $gitGuardSettingsJson = [System.IO.File]::ReadAllText($settings) | ConvertFrom-Json
  $hasGitGuard = @($gitGuardSettingsJson.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Bash' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $gitGuardCommand }).Count -gt 0
  if ($hasGitGuard) {
    Write-Host "  git-guard hook  -- already present in settings.json"
  } else {
    Merge-HookInto $settings 'PreToolUse' (Join-Path $RepoDir 'hooks/claude/pretooluse-git-guard.json') $scriptsFwd
    Write-Host "  git-guard hook  -> merged into settings.json (PreToolUse on Bash; GITGUARD_DISABLED=1 to turn off)"
  }
  # plan-gate ships as TWO separate PreToolUse entries (Skill+todo.md edits,
  # and Bash git/gh mutations) pointing at the same command, added additively
  # rather than as one combined entry so a user who deletes just one gets it
  # re-added without disturbing the other. Per-entry checks (matcher +
  # command, not the old coarse $raw.Contains('plan-gate')) mirror the Codex
  # plan-gate pilot's PreToolUse/PostToolUse pair-repair below: append
  # whichever of the two entries is absent. Re-read fresh (not the stale
  # $raw captured before this block) since earlier merges in this same run
  # may have changed the file.
  $planCommand = "node `"$scriptsFwd/plan-gate.js`""
  $planSettingsJson = [System.IO.File]::ReadAllText($settings) | ConvertFrom-Json
  $hasPlanStamp = @($planSettingsJson.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Skill|Edit|Write|MultiEdit' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planCommand }).Count -gt 0
  $hasPlanBash = @($planSettingsJson.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Bash' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planCommand }).Count -gt 0
  if ($hasPlanStamp -and $hasPlanBash) {
    Write-Host "  plan-gate hook  -- already present in settings.json"
  } else {
    if (-not $hasPlanStamp) { Merge-HookInto $settings 'PreToolUse' (Join-Path $RepoDir 'hooks/claude/pretooluse-plan-gate.json') $scriptsFwd }
    if (-not $hasPlanBash) { Merge-HookInto $settings 'PreToolUse' (Join-Path $RepoDir 'hooks/claude/pretooluse-plan-gate-bash.json') $scriptsFwd }
    Write-Host "  plan-gate hook  -> merged into settings.json (PreToolUse on Skill+todo.md edits and Bash git/gh mutations, file writes, and todo.md shell writes; PLANGATE_DISABLED=1 to turn off, PLANGATE_MUTATION_THRESHOLD to tune the mutation count)"
  }
  Write-Host "  done. New Claude Code sessions pick this up automatically."
}

function Install-Copilot {
  Write-Host "GitHub Copilot (user scope: ~/.copilot)"
  $base = Join-Path $HomeDir '.copilot'
  Copy-Skills (Join-Path $base 'skills')
  Remove-StaleInstalled (Join-Path $base 'skills') (Get-SkillNames 'portable')
  Copy-CopilotAgents (Join-Path $base 'agents')
  Remove-StaleInstalled (Join-Path $base 'agents') (Get-AgentNames 'agent.md')
  Install-Digest (Join-Path $base 'core-rules.md')
  Install-Instructions (Join-Path $base 'copilot-instructions.md')

  # Repo-owned Copilot model default, re-asserted on every install (PT_KEEP_MODEL=1
  # keeps an existing per-machine choice): "auto" lets Copilot route to the best
  # model per task (https://github.blog/changelog/2026-07-01-copilot-cli-auto-model-selection-routes-based-on-task).
  # Applied only when settings.json parses as plain JSON: a JSONC file with
  # comments is left untouched (warn).
  $csettings = Join-Path $base 'settings.json'
  $parses = $true
  if (Test-Path -LiteralPath $csettings) {
    try { [System.IO.File]::ReadAllText($csettings) | ConvertFrom-Json | Out-Null } catch { $parses = $false }
  }
  if ((Test-Path -LiteralPath $csettings) -and -not $parses) {
    Write-Host "  model default   -- $csettings isn't plain JSON (JSONC comments?); NOT modified. Add ""model"":""auto"" by hand."
  } else {
    New-Item -ItemType Directory -Force -Path $base | Out-Null
    if (-not (Test-Path -LiteralPath $csettings)) { [System.IO.File]::WriteAllText($csettings, '{}', $Utf8NoBom) }
    Set-JsonDefault $csettings 'model' 'auto' 'model default'
  }

  $hooksDir = Join-Path $base 'hooks'
  $scripts = Join-Path $base 'scripts'
  New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
  New-Item -ItemType Directory -Force -Path $scripts | Out-Null
  $scriptsFwd = $scripts.Replace('\', '/')
  # Shared scripts: the core-rules digest (replaces the old inline bash+jq
  # throttle, so Copilot no longer needs jq at runtime) and the universal
  # gateguard. UNVERIFIED: the Copilot CLI wasn't available to test against
  # locally; the wire format follows the docs + the proven core-rules.json shape.
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/core-rules-digest.js') -Destination (Join-Path $scripts 'core-rules-digest.js') -Force
  Write-Host "  digest script   -> ~/.copilot/scripts/core-rules-digest.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/gateguard.js') -Destination (Join-Path $scripts 'gateguard.js') -Force
  Write-Host "  gateguard script-> ~/.copilot/scripts/gateguard.js"
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/git-guard.js') -Destination (Join-Path $scripts 'git-guard.js') -Force
  Write-Host "  git-guard script-> ~/.copilot/scripts/git-guard.js"
  Install-RenderedHookFile (Join-Path $RepoDir 'hooks/copilot/core-rules.json') (Join-Path $hooksDir 'core-rules.json') $scriptsFwd 'existing hook'
  Write-Host "  hook            -> ~/.copilot/hooks/core-rules.json (postToolUse, 10-min throttle)"
  Install-RenderedHookFile (Join-Path $RepoDir 'hooks/copilot/pretooluse-gateguard.json') (Join-Path $hooksDir 'pretooluse-gateguard.json') $scriptsFwd 'existing gateguard hook'
  Write-Host "  gateguard hook  -> ~/.copilot/hooks/pretooluse-gateguard.json (preToolUse on create|edit)"
  Install-RenderedHookFile (Join-Path $RepoDir 'hooks/copilot/pretooluse-git-guard.json') (Join-Path $hooksDir 'pretooluse-git-guard.json') $scriptsFwd 'existing git-guard hook'
  Write-Host "  git-guard hook  -> ~/.copilot/hooks/pretooluse-git-guard.json (preToolUse on bash|powershell; GITGUARD_DISABLED=1 to turn off)"
  Write-Host "  done. Hooks need node at runtime. Start a NEW copilot session to load."
}

function Install-Codex {
  Write-Host "Codex (user scope: ~/.codex; skills in ~/.agents/skills)"
  $codex = Join-Path $HomeDir '.codex'
  $scripts = Join-Path $codex 'scripts'
  Copy-Skills (Join-Path (Join-Path $HomeDir '.agents') 'skills')
  foreach ($s in $NonCopilotSkills) {
    Copy-Tree (Join-Path (Join-Path $RepoDir 'skills') $s) (Join-Path (Join-Path (Join-Path $HomeDir '.agents') 'skills') $s)
    Write-Host "  skill (non-Copilot) -> ~/.agents/skills/$s"
  }
  Remove-StaleInstalled (Join-Path (Join-Path $HomeDir '.agents') 'skills') (Get-SkillNames 'all')
  Copy-CodexAgents (Join-Path $codex 'agents')
  Remove-StaleInstalled (Join-Path $codex 'agents') (Get-AgentNames 'toml')
  Install-Digest (Join-Path $codex 'core-rules.md')
  Install-Instructions (Join-Path $codex 'AGENTS.md')
  # Repo-owned plan-mode default, re-asserted on every install: raise reasoning effort in Plan
  # mode only. Not gated by PT_KEEP_MODEL (that opt-out covers model,
  # output-style, artifact, and auto-background settings only).
  Set-TomlDefault (Join-Path $codex 'config.toml') 'plan_mode_reasoning_effort' 'xhigh'

  $hooks = Join-Path $codex 'hooks.json'
  New-Item -ItemType Directory -Force -Path $codex | Out-Null
  New-Item -ItemType Directory -Force -Path $scripts | Out-Null
  if (-not (Test-Path -LiteralPath $hooks)) { [System.IO.File]::WriteAllText($hooks, '{"hooks":{}}', $Utf8NoBom) }
  # Shared scripts: the core-rules digest (replaces the old inline `cat`) plus
  # gateguard + delivery-gate, plus the Codex-specific plan gate.
  # Codex's Stop payload and apply_patch PreToolUse are Claude-shaped, so the
  # universal scripts run here unchanged (dialect sniffed at runtime).
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/core-rules-digest.js') -Destination (Join-Path $scripts 'core-rules-digest.js') -Force
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/gateguard.js') -Destination (Join-Path $scripts 'gateguard.js') -Force
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/git-guard.js') -Destination (Join-Path $scripts 'git-guard.js') -Force
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/delivery-gate.js') -Destination (Join-Path $scripts 'delivery-gate.js') -Force
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks/codex/plan-gate-pilot.js') -Destination (Join-Path $scripts 'plan-gate.js') -Force
  Write-Host "  scripts         -> ~/.codex/scripts/{core-rules-digest,gateguard,git-guard,delivery-gate,plan-gate}.js"

  $scriptsFwd = $scripts.Replace('\', '/')
  $raw = [System.IO.File]::ReadAllText($hooks)
  if ($raw.Contains('core-rules')) {
    Write-Host "  hook            -- already present in hooks.json"
  } else {
    Merge-HookInto $hooks 'UserPromptSubmit' (Join-Path $RepoDir 'hooks/codex/hooks.json') $scriptsFwd
    Write-Host "  hook            -> merged into hooks.json (UserPromptSubmit, per turn)"
  }
  if ($raw.Contains('gateguard')) {
    Write-Host "  gateguard hook  -- already present in hooks.json"
  } else {
    Merge-HookInto $hooks 'PreToolUse' (Join-Path $RepoDir 'hooks/codex/pretooluse-gateguard.json') $scriptsFwd
    Write-Host "  gateguard hook  -> merged into hooks.json (PreToolUse on apply_patch; GATEGUARD_DISABLED=1 to turn off)"
  }
  # Per-entry check (matcher + command, not the coarse $raw.Contains('git-guard')
  # this repo already moved plan-gate off of below): a whole-file substring
  # check would be fooled by any other occurrence of 'git-guard' in the file,
  # for example a user permission-allowlist entry naming the script path, and
  # silently leave the actual hook entry missing after it was deleted.
  $gitGuardCommand = "node `"$scriptsFwd/git-guard.js`""
  $gitGuardHooksJson = [System.IO.File]::ReadAllText($hooks) | ConvertFrom-Json
  $hasGitGuard = @($gitGuardHooksJson.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Bash' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $gitGuardCommand }).Count -gt 0
  if ($hasGitGuard) {
    Write-Host "  git-guard hook  -- already present in hooks.json"
  } else {
    Merge-HookInto $hooks 'PreToolUse' (Join-Path $RepoDir 'hooks/codex/pretooluse-git-guard.json') $scriptsFwd
    Write-Host "  git-guard hook  -> merged into hooks.json (PreToolUse on Bash; GITGUARD_DISABLED=1 to turn off)"
  }
  if ($raw.Contains('delivery-gate')) {
    Write-Host "  delivery hook   -- already present in hooks.json"
  } else {
    Merge-HookInto $hooks 'Stop' (Join-Path $RepoDir 'hooks/codex/stop-delivery-gate.json') $scriptsFwd
    Write-Host "  delivery hook   -> merged into hooks.json (Stop; warn-only, DELIVERY_GATE_BLOCK=1 to enforce)"
  }
  $hookSettings = [System.IO.File]::ReadAllText($hooks) | ConvertFrom-Json
  $planPreCommand = "node `"$scriptsFwd/plan-gate.js`" --pre"
  $planPostCommand = "node `"$scriptsFwd/plan-gate.js`" --post"
  $planSessionCommand = "node `"$scriptsFwd/plan-gate.js`" --session-start"
  $hasPlanSessionStart = @($hookSettings.hooks.SessionStart | Where-Object { $_.matcher -eq 'startup|resume' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planSessionCommand }).Count -gt 0
  $hasPlanApplyPre = @($hookSettings.hooks.PreToolUse | Where-Object { $_.matcher -eq 'apply_patch' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planPreCommand }).Count -gt 0
  $hasPlanBashPre = @($hookSettings.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Bash' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planPreCommand }).Count -gt 0
  $hasPlanApplyPost = @($hookSettings.hooks.PostToolUse | Where-Object { $_.matcher -eq 'apply_patch' } | ForEach-Object { $_.hooks } | ForEach-Object { $_ } | Where-Object { $_.command -eq $planPostCommand }).Count -gt 0
  if ($hasPlanSessionStart -and $hasPlanApplyPre -and $hasPlanBashPre -and $hasPlanApplyPost) {
    Write-Host "  plan-gate hook  -- already present in hooks.json"
  } else {
    $template = Get-RenderedHook (Join-Path $RepoDir 'hooks/codex/plan-gate-pilot-hooks.json') $scriptsFwd | ConvertFrom-Json
    if (-not $hasPlanSessionStart) {
      if (-not ($hookSettings.hooks.PSObject.Properties.Name -contains 'SessionStart')) {
        $hookSettings.hooks | Add-Member -NotePropertyName 'SessionStart' -NotePropertyValue @() -Force
      }
      $hookSettings.hooks.SessionStart = @(@($hookSettings.hooks.SessionStart) + @($template.hooks.SessionStart))
    }
    if (-not $hasPlanApplyPre) {
      $entry = @($template.hooks.PreToolUse | Where-Object { $_.matcher -eq 'apply_patch' })
      if (-not ($hookSettings.hooks.PSObject.Properties.Name -contains 'PreToolUse')) {
        $hookSettings.hooks | Add-Member -NotePropertyName 'PreToolUse' -NotePropertyValue @() -Force
      }
      $hookSettings.hooks.PreToolUse = @(@($hookSettings.hooks.PreToolUse) + $entry)
    }
    if (-not $hasPlanBashPre) {
      $entry = @($template.hooks.PreToolUse | Where-Object { $_.matcher -eq 'Bash' })
      if (-not ($hookSettings.hooks.PSObject.Properties.Name -contains 'PreToolUse')) {
        $hookSettings.hooks | Add-Member -NotePropertyName 'PreToolUse' -NotePropertyValue @() -Force
      }
      $hookSettings.hooks.PreToolUse = @(@($hookSettings.hooks.PreToolUse) + $entry)
    }
    if (-not $hasPlanApplyPost) {
      if (-not ($hookSettings.hooks.PSObject.Properties.Name -contains 'PostToolUse')) {
        $hookSettings.hooks | Add-Member -NotePropertyName 'PostToolUse' -NotePropertyValue @() -Force
      }
      $hookSettings.hooks.PostToolUse = @(@($hookSettings.hooks.PostToolUse) + @($template.hooks.PostToolUse))
    }
    [System.IO.File]::WriteAllText($hooks, ($hookSettings | ConvertTo-Json -Depth 16), $Utf8NoBom)
    Write-Host "  plan-gate hook  -> repaired in hooks.json (SessionStart baseline + apply_patch PreToolUse/PostToolUse + Bash PreToolUse; mutation gate blocks at PLANGATE_MUTATION_THRESHOLD)"
  }
  Write-Host "  done. Hooks need node at runtime. Start a new codex session to load."
}

if ($Target -notin @('claude', 'copilot', 'codex', 'all')) { Usage }

Confirm-Node
Install-GlobalGitignore
Write-Host ''

switch ($Target) {
  'claude'  { Install-Claude }
  'copilot' { Install-Copilot }
  'codex'   { Install-Codex }
  'all'     { Install-Claude; Write-Host ''; Install-Copilot; Write-Host ''; Install-Codex }
}
