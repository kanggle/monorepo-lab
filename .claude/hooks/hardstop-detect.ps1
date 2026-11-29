# hardstop-detect.ps1 — auto-inject Hard Stop 4-block remediation messages
#
# PreToolUse hook for Edit + Write. Detects the 5 mechanically-detectable Hard
# Stop triggers (HARDSTOP-01 / -03 / -05 / -09 / -10) and emits a JSON
# {decision: "block", reason: <4-block stanza>} so the agent's next turn
# receives the standardised remediation message.
#
# Stanza body source = platform/hardstop-rules.md (single source of truth,
# mirrored as a catalog in CLAUDE.md § Hard Stop Rules — see TASK-MONO-099).
# Hook injects only the file path / line number into the parameterised template.
# Drift between hook output and the canonical platform/hardstop-rules.md stanza
# is currently a manual-sync responsibility; the fixtures under
# .claude/hooks/__tests__/ guard the stanza ID and 4-block shape but do not
# byte-compare body content (see TASK-MONO-099 § Out of Scope for the
# drift-detection follow-up).
#
# Reference: platform/lint-remediation-message-standard.md
# Provenance: TASK-MONO-060 (Phase 3 of OpenAI Harness gap A).

$reader    = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), [System.Text.Encoding]::UTF8)
$inputJson = $reader.ReadToEnd()

function Write-Block {
    param([string]$Stanza)
    $result = @{
        decision = "block"
        reason   = $Stanza
    }
    $result | ConvertTo-Json -Compress
    exit 0
}

# A monorepo root carries both CLAUDE.md and tasks/INDEX.md. One predicate, used by
# both branches of Get-RepoRoot — two copies would drift (TASK-MONO-846).
function Test-MonorepoRoot {
    param([string]$Dir)
    return ((Test-Path (Join-Path $Dir "CLAUDE.md") -PathType Leaf -ErrorAction SilentlyContinue) -and
            (Test-Path (Join-Path $Dir "tasks/INDEX.md") -PathType Leaf -ErrorAction SilentlyContinue))
}

function Get-RepoRoot {
    param([string]$StartPath)
    if (-not $StartPath) { return $null }
    $dir = if (Test-Path $StartPath -PathType Container) { $StartPath } else { Split-Path -Parent $StartPath }
    while ($dir -and (Test-Path $dir)) {
        # TASK-MONO-846: a `.git` directory alone used to be accepted as the root, so ANY git
        # repo was "the monorepo" — a non-monorepo repo with a projects/<x>/ folder (measured:
        # an agent-memory repo) had every edit blocked as HARDSTOP-01. A git repo without the
        # monorepo markers is outside this hook's jurisdiction: stop here and fail open, and do
        # not keep walking up into an enclosing monorepo (a clone inside it is not its content).
        if (Test-Path (Join-Path $dir ".git") -PathType Container) {
            if (Test-MonorepoRoot -Dir $dir) { return $dir }
            return $null
        }
        # Worktrees have a `.git` FILE, not a directory, and resolve through this branch.
        if (Test-MonorepoRoot -Dir $dir) { return $dir }
        $parent = Split-Path -Parent $dir
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    return $null
}

function Find-ProjectMdAncestor {
    param([string]$StartPath, [string]$RepoRoot)
    if (-not $StartPath) { return $null }
    $dir = if (Test-Path $StartPath -PathType Container) { $StartPath } else { Split-Path -Parent $StartPath }
    while ($dir) {
        if (Test-Path (Join-Path $dir "PROJECT.md") -PathType Leaf -ErrorAction SilentlyContinue) {
            return $dir
        }
        if ($RepoRoot -and ($dir -eq $RepoRoot)) { break }
        $parent = Split-Path -Parent $dir
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    return $null
}

try {
    $data = $inputJson | ConvertFrom-Json
    $filePath   = ""
    $oldString  = ""
    $newString  = ""

    if ($data.tool_input) {
        if ($data.tool_input.file_path)   { $filePath  = $data.tool_input.file_path }
        if ($data.tool_input.old_string)  { $oldString = $data.tool_input.old_string }
        if ($data.tool_input.new_string)  { $newString = $data.tool_input.new_string }
        elseif ($data.tool_input.content) { $newString = $data.tool_input.content }
    }

    if (-not $filePath) { exit 0 }

    # ===== Allowlist =====
    #
    # portfolio-sync derivation workdirs (mirrors protect-main-branch.ps1):
    # scripts/sync-portfolio.sh rewrites extracted copies of each project.
    if ($filePath -match 'portfolio-sync') { exit 0 }
    if ($data.cwd -and $data.cwd -match 'portfolio-sync') { exit 0 }

    # Meta-config: edits to .claude/hooks/ itself MAY reference project names in
    # detection-pattern allow-lists. Skip self-fire.
    $relPath = $filePath -replace '\\', '/'
    if ($relPath -match '(?:^|/)\.claude/hooks/') { exit 0 }

    $repoRoot = Get-RepoRoot -StartPath $filePath
    if (-not $repoRoot) {
        # File is entirely outside any monorepo — hook has no jurisdiction. Fail open.
        # HARDSTOP-01 still fires below for files INSIDE a monorepo without a PROJECT.md ancestor.
        exit 0
    }

    # Compute path relative to repo root for clearer stanza messages
    $repoRootNorm = ($repoRoot -replace '\\', '/').TrimEnd('/')
    $relFromRoot = $relPath
    if ($relPath.StartsWith($repoRootNorm)) {
        $relFromRoot = $relPath.Substring($repoRootNorm.Length).TrimStart('/')
    }

    # Shared paths — files that must remain project-agnostic
    $sharedPathPattern = '^(platform|rules|\.claude|libs|tasks/templates|docs/guides|CLAUDE\.md|TEMPLATE\.md|build\.gradle|settings\.gradle)(?:$|/)'
    $isSharedFile = $relFromRoot -match $sharedPathPattern

    # ===== HARDSTOP-05: edit on task file under tasks/in-progress/, tasks/review/ or tasks/done/ =====
    # These are frozen per tasks/INDEX.md § Move Rules + projects/<name>/tasks/INDEX.md.
    #
    # TASK-MONO-402: `done` was absent from the path regex below while this stanza's own
    # [VIOLATION]/[WHY] text named it as frozen — so the repo's record of what actually
    # happened was the one lifecycle stage nothing guarded. The regex now says what the
    # message says.
    #
    # The lifecycle-move exception is what keeps close chores working: `/review-task`
    # § Close Chore edits `Status: review -> done` INSIDE tasks/done/, after the `git mv`.
    # That edit is a lifecycle move, so it clears below before the path check runs.
    # Re-probe an actual close chore against any change to that exception.
    #
    # Lifecycle Status-field moves are allowed: simulate each `<from>` -> `<to>` lifecycle swap
    # on old_string. If swapping the first occurrence yields exactly new_string, the edit is a
    # lifecycle move. Catches both single-token edits and contextual edits like
    # "# Status\n\nready" -> "# Status\n\nreview".
    $lifecycleTokens = @('ready', 'in-progress', 'review', 'done')
    $isLifecycleMove = $false
    if ($oldString -and $newString -and $oldString -ne $newString) {
        foreach ($from in $lifecycleTokens) {
            foreach ($to in $lifecycleTokens) {
                if ($from -eq $to) { continue }
                $idx = $oldString.IndexOf($from)
                if ($idx -ge 0) {
                    $simulated = $oldString.Substring(0, $idx) + $to + $oldString.Substring($idx + $from.Length)
                    if ($simulated -eq $newString) {
                        $isLifecycleMove = $true
                        break
                    }
                }
            }
            if ($isLifecycleMove) { break }
        }
    }

    # ===== TASK-MONO-591: two narrow repairs on a frozen file =====
    #
    # The freeze is right and stays. What was missing is a correction PATH — "the record is
    # wrong" and "it cannot be fixed" came out of the same rule (TASK-MONO-589 named this
    # and deferred it). AC-0 measured the population before prescribing. Across 2303 done/
    # task files: 500 whose Status field states something FALSE, 714 with no Status heading
    # at all, 2 carrying unresolved merge-conflict markers, 1 with the prose-header shape
    # the ticket was written about.
    #
    # The 500 are deliberately NOT corrected (owner decision, 2026-08-28). The leak already
    # stopped — every wrong file carries an early ID (root's highest wrong is 73 against a
    # queue reaching 597; erp/finance/console have zero) — they are an immutable log of what
    # was written at the time, and a guard over them would be RED on 500 files on day one,
    # which is precisely how a guard gets switched off. The 714 with no heading state
    # nothing false; absence is not a wrong claim. Only the 2 + 1 below are repaired.
    #
    # 🔴 Both rules are shaped so they CANNOT widen into arbitrary editing. Opening that is
    #    the failure this ticket was told to avoid — it would undo TASK-MONO-402.

    # (R1) Conflict-marker repair. `new_string` must be a BARE lifecycle token, and that
    # token must already appear as one of the sides inside the conflict. So the edit can
    # only collapse a conflict to a value the file already held; it cannot introduce one.
    $isConflictRepair = $false
    if ($oldString -and $newString -and ($oldString -match '(?m)^<{7}')) {
        $trimmedNew = $newString.Trim()
        if ($lifecycleTokens -contains $trimmedNew -and
            $oldString -match ('(?m)^\s*' + [regex]::Escape($trimmedNew) + '\s*$')) {
            $isConflictRepair = $true
        }
    }

    # (R2) Append-only correction block. `new_string` must START WITH `old_string` character
    # for character, so nothing existing can be removed or altered — a correction is an
    # ADDITION, never a rewrite. Without that prefix requirement this exception would be a
    # hole rather than a door: the repo's discipline is that an observation recorded at the
    # time stays recorded (TASK-MONO-574 kept its superseded measurement block for exactly
    # this reason), and the thing being corrected is a stale STATE DECLARATION, not an
    # observation.
    #
    # The heading anchor is deliberately ASCII. This file is PowerShell on a CP949 host,
    # where comparing against a Korean literal is one codepage away from silently never
    # matching — and a predicate that never matches turns this into a permanent block with
    # no error to explain it. The prose after the anchor may be in any language.
    #
    # 🔴 TASK-MONO-692 — a `---` section-separator immediately before the heading is
    # accepted. Every other section in this repo's task files is preceded by one (the
    # convention runs through this very file's own [REMEDIATION] text once it lands in a
    # task body), and this rule's own remediation #4 tells the agent to "append a
    # correction section", which reads as "follow the file's existing section shape" —
    # not as "omit the separator every sibling section uses". Rejecting exactly the shape
    # the remediation implies made the append look forbidden instead of guided (observed
    # twice in one session: TASK-PC-FE-282/289). The separator line is optional and, if
    # present, must be alone on its own line — nothing else can hide between old_string
    # and the heading, so this only widens the accepted SHAPE of the append, not what an
    # append is allowed to contain.
    $isCorrectionAppend = $false
    if ($oldString -and $newString -and
        $newString.Length -gt $oldString.Length -and $newString.StartsWith($oldString)) {
        $appended = $newString.Substring($oldString.Length)
        $appendedLines = @($appended -split "`n" | Where-Object { $_.Trim() -ne '' })
        $headingIdx = 0
        if ($appendedLines.Count -gt 0 -and $appendedLines[0].Trim() -match '^-{3,}$') {
            $headingIdx = 1
        }
        $firstContent = if ($appendedLines.Count -gt $headingIdx) { $appendedLines[$headingIdx] } else { $null }
        if ($firstContent -and $firstContent.Trim() -match '^##\s+CORRECTION\b') {
            $isCorrectionAppend = $true
        }
    }

    $isFrozenRepair = $isLifecycleMove -or $isConflictRepair -or $isCorrectionAppend

    # 🔴 `in-progress/` is deliberately NOT in this set (TASK-MONO-589). It used to be, and
    # that contradicted every `tasks/INDEX.md` in the repo — all 9 name `review/` and `done/`
    # as the frozen stages and none names `in-progress/`, while the same files define
    # `ready -> in-progress` as "Allowed only when implementation starts" and the impl PR as
    # one that "moves the task file through `in-progress/` to `review/`". A task therefore
    # sits in `in-progress/` for the whole implementation, and freezing it left nowhere to
    # record what that implementation found. Practice had already picked the INDEX side:
    # 51c0cff53 (#3452) edits an `in-progress/` body and is an ancestor of `main`.
    # The 08-27 session hit this block twice and stopped both times.
    if (-not $isFrozenRepair -and $relFromRoot -match '(?:^|/)tasks/(review|done)/[^/]+\.md$') {
        $stage  = $matches[1]
        $taskId = (($relFromRoot -split '/') | Select-Object -Last 1) -replace '\.md$', ''
        $stanza = @"
[VIOLATION] HARDSTOP-05: Task ``$taskId`` is being edited under ``$relFromRoot`` which is in ``tasks/$stage/`` — frozen per lifecycle rules (``review/`` and ``done/`` task files must not be modified except via lifecycle Status-field moves).
[WHY] ``review/`` and ``done/`` task files are frozen: editing one rewrites the record of what was reviewed and what was decided. ``in-progress/`` is NOT frozen — the lifecycle moves a task there when implementation starts, so that file is the working document (``tasks/INDEX.md`` § Move Rules). Unfiled work still bypasses lifecycle review, and the ready-queue signal is the public surface external observers read to know what's available.
[REMEDIATION] Choose one:
  1. If the work is new, author the task file in the correct ``tasks/ready/`` (root ``tasks/ready/`` for monorepo-level work per ``tasks/INDEX.md``; ``projects/<name>/tasks/ready/`` for project-internal work) and land it via a spec PR before any impl commits.
  2. If the work is a fix to an already-merged task, create a new fix task in ``ready/`` referencing the original task ID in its Goal section (per ``tasks/INDEX.md`` § Review Rules).
  3. If unclear which lifecycle applies, consult ``tasks/INDEX.md`` § "When to Use Root vs Project Tasks" decision table.
  4. If the frozen file's own STATE DECLARATION is now false (it says work is pending that has since been decided), append a correction section — a heading matching ``## CORRECTION`` at the END of the file (optionally preceded by a ``---`` section-separator on its own line, matching this repo's own section convention — TASK-MONO-692), adding only, deleting nothing (TASK-MONO-591). A correction states what is true now; it never edits or removes what was recorded then. If instead you want to change an observation, you do not — that measurement is a fact about its own date.
[REFERENCE] CLAUDE.md § Task Rules + tasks/INDEX.md § Move Rules
"@
        Write-Block $stanza
    }

    # ===== HARDSTOP-01: no PROJECT.md walking up from a project-relative path =====
    # Skip for shared paths (these are repo-root-level and have no PROJECT.md by design).
    # Skip for paths outside both shared and projects/ (e.g. /tmp scratch).
    if (-not $isSharedFile) {
        $isUnderProjects = $relFromRoot -match '^projects/'
        if ($isUnderProjects) {
            # Resolve absolute path of the directory to check
            $absDir = Join-Path $repoRoot (Split-Path -Parent $relFromRoot)
            $projectMdDir = Find-ProjectMdAncestor -StartPath $absDir -RepoRoot $repoRoot
            if (-not $projectMdDir) {
                $stanza = @"
[VIOLATION] HARDSTOP-01: No ``PROJECT.md`` is locatable walking up from ``$relFromRoot`` to the repo root.
[WHY] Every implementation request must resolve to exactly one project so rule layers (domain + traits) can be loaded; without ``PROJECT.md`` the rule resolver has no anchor and would silently default — Identify the Target Project is a CLAUDE.md prerequisite, not a fallback.
[REMEDIATION] Choose one:
  1. Move the working location into an existing project: ``cd projects/<name>/`` where ``<name>`` matches the request scope (see ``docs/project-overview.md`` § 2 for the active project catalog).
  2. If the request is monorepo-level (touching ``libs/``, ``platform/``, ``rules/``, ``.claude/``, ``tasks/templates/``, ``docs/guides/``, ``CLAUDE.md``, ``TEMPLATE.md``), reframe as a root task per ``tasks/INDEX.md`` § "When to Use Root vs Project Tasks" and operate from repo root.
  3. If a new project is genuinely needed, file a ``tasks/ready/TASK-MONO-XXX-bootstrap-<project>.md`` and pause; do not implement before the project skeleton lands.
[REFERENCE] CLAUDE.md § Identify the Target Project (Read First)
"@
                Write-Block $stanza
            }
        }
    }

    # ===== HARDSTOP-03: shared library file contains project-specific content =====
    # Fire when target is shared AND new_string references a project name as a path token
    # or as a code-fenced identifier. Per-line `<!-- hardstop-allow: <reason> -->` annotation
    # immediately above a line suppresses detection for that line.
    if ($isSharedFile -and $newString) {
        # Build project list from repo (cached only within this invocation)
        $projectsDir = Join-Path $repoRoot "projects"
        $projectNames = @()
        if (Test-Path $projectsDir -PathType Container) {
            $projectNames = Get-ChildItem -Path $projectsDir -Directory -ErrorAction SilentlyContinue |
                Where-Object { Test-Path (Join-Path $_.FullName "PROJECT.md") -PathType Leaf } |
                ForEach-Object { $_.Name }
        }
        # Also accept the short forms used colloquially
        $shortAliases = @{
            'ecommerce-microservices-platform' = @('ecommerce', 'ecom')
            'fan-platform'                     = @('fan-platform', 'fan')
            'iam-platform'                     = @('iam-platform', 'iam')
            'scm-platform'                     = @('scm-platform', 'scm')
            'wms-platform'                     = @('wms-platform', 'wms')
        }
        $allTokens = @()
        foreach ($name in $projectNames) {
            $allTokens += $name
            if ($shortAliases.ContainsKey($name)) {
                $allTokens += $shortAliases[$name]
            }
        }
        $allTokens = $allTokens | Sort-Object -Unique

        $lines = $newString -split "`r?`n"
        $hit = $null
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $line = $lines[$i]
            # Skip if previous line carries the allow annotation
            if ($i -gt 0 -and $lines[$i - 1] -match '<!--\s*hardstop-allow:') { continue }
            foreach ($tok in $allTokens) {
                # Path-token form: "projects/<tok>/" or "apps/<tok>/"
                if ($line -match "(?:projects|apps)/$([regex]::Escape($tok))/") {
                    $hit = @{ token = $tok; line = $i + 1; raw = $line.Trim() }
                    break
                }
            }
            if ($hit) { break }
        }
        if ($hit) {
            $tok    = $hit.token
            $lineNo = $hit.line
            $stanza = @"
[VIOLATION] HARDSTOP-03: Shared library file ``$relFromRoot`` references project ``$tok`` (path-token form) at line $lineNo.
[WHY] Shared paths (``platform/``, ``rules/``, ``.claude/``, ``libs/``, ``tasks/templates/``, ``docs/guides/``) must remain project-agnostic so every project can adopt them unchanged; mixing project-specific content here breaks the Library vs Project boundary that this rule library is built on.
[REMEDIATION] Choose one:
  1. Move the offending content back to the owning project under ``projects/$tok/`` (apps / specs / knowledge / docs as appropriate) and keep the shared file generic.
  2. If the content is genuinely cross-service / cross-project, propose promotion via ``docs/adr/ADR-MONO-XXX-<slug>.md`` proposing a generic abstraction, and PAUSE this task until the ADR is ACCEPTED.
  3. If the content is documentation noise (example / illustration), replace it with an abstract placeholder (``<service>``, ``<entity>``) per existing precedent — or add an ``<!-- hardstop-allow: <reason> -->`` annotation on the preceding line if the reference is intentional.
[REFERENCE] platform/shared-library-policy.md § Forbidden in Shared Libraries
"@
            Write-Block $stanza
        }
    }

    # ===== HARDSTOP-09 / HARDSTOP-10 =====
    # Detection scope: edits under projects/<name>/apps/<service>/src/main/ (HARDSTOP-09)
    # or edits to projects/<name>/specs/services/<service>/architecture.md (HARDSTOP-10).
    if ($relFromRoot -match '^projects/(?<proj>[^/]+)/apps/(?<svc>[^/]+)/src/main/') {
        $proj = $matches['proj']
        $svc  = $matches['svc']
        $archPath = Join-Path $repoRoot ("projects/$proj/specs/services/$svc/architecture.md")
                if (-not (Test-Path $archPath -PathType Leaf)) {
            # ===== HARDSTOP-09 Option-3 deferred-skeleton recognition guard =====
            # platform/hardstop-rules.md HARDSTOP-09 Remediation Option 3 allows a
            # reversible+local deferred skeleton: an inline citation of the choice
            # + a follow-up tasks/ready/ task to backfill architecture.md. The
            # ADR-MONO-008/016 § D6.2 PR-B bootstrap pattern is exactly this.
            # Suppress ONLY when BOTH signals hold; otherwise fall through and fire
            # (fail-closed — NOT a blanket bypass; Option 3 is the rule-sanctioned
            # escape and the reviewer still verifies substance). Provenance:
            # TASK-MONO-120 (erp PR-B (g)(1) over-fire — finance PR-B was the same
            # target; `git log --diff-filter=A` showed finance architecture.md
            # first appeared at TASK-FIN-BE-001 #597, not at the bootstrap PR-B).
            $post09 = ""
            $absFile09 = Join-Path $repoRoot $relFromRoot
            if ($data.tool_name -eq 'Write' -or ($data.tool_input -and $data.tool_input.content)) {
                $post09 = $newString
            } elseif (Test-Path $absFile09 -PathType Leaf) {
                # TASK-MONO-405: -Encoding UTF8 everywhere this hook reads a repo file.
                # WinPS 5.1 defaults Get-Content to the host ANSI codepage, so on a
                # non-UTF-8 host every non-ASCII character in a spec or task file
                # (em-dashes, Korean) decodes wrong — and a guard that compares against
                # misread text silently stops matching. The guard does not fail loudly;
                # it just stops seeing.
                $existing09 = Get-Content -Raw -Encoding UTF8 -Path $absFile09 -ErrorAction SilentlyContinue
                if ($existing09 -and $oldString -and $newString -and $existing09.Contains($oldString)) {
                    $post09 = $existing09.Replace($oldString, $newString)
                } elseif ($existing09) {
                    $post09 = $existing09
                } else {
                    $post09 = $newString
                }
            } else {
                $post09 = $newString
            }
            $hs09HasCitation = ($post09 -and $post09 -match '(?im)HARDSTOP-09\b[^\r\n]{0,80}\bOption\s*3\b')
            $hs09HasBackfillTask = $false
            if ($hs09HasCitation) {
                $hs09ReadyDirs = @(
                    (Join-Path $repoRoot 'tasks/ready'),
                    (Join-Path $repoRoot ("projects/$proj/tasks/ready"))
                )
                foreach ($rd in $hs09ReadyDirs) {
                    if (Test-Path $rd -PathType Container) {
                        $hs09Cand = Get-ChildItem -Path $rd -Filter 'TASK-*.md' -File -ErrorAction SilentlyContinue |
                            Where-Object { $_.Name -match '(?i)^TASK-[A-Z0-9-]*BE-' }
                        foreach ($hc in $hs09Cand) {
                            $hs09Body = Get-Content -Raw -Encoding UTF8 -Path $hc.FullName -ErrorAction SilentlyContinue
                            if ($hs09Body -and $hs09Body -match 'architecture\.md') { $hs09HasBackfillTask = $true; break }
                        }
                    }
                    if ($hs09HasBackfillTask) { break }
                }
            }
            $hs09Option3Ok = ($hs09HasCitation -and $hs09HasBackfillTask)
            if (-not $hs09Option3Ok) {
            $stanza = @"
[VIOLATION] HARDSTOP-09: Task implementation under ``projects/$proj/apps/$svc/src/main/`` requires a service architecture declaration, but ``projects/$proj/specs/services/$svc/architecture.md`` does not exist.
[WHY] Architecture decisions made implicitly during implementation produce code that later cannot be defended against "why was this chosen" review questions — and shape every downstream task that builds on the same service. The Architecture Decision Rule (``platform/architecture-decision-rule.md``) forbids choosing architecture during implementation.
[REMEDIATION] Choose one:
  1. Author / update ``projects/$proj/specs/services/$svc/architecture.md`` recording the decision (chosen style + rejected alternatives + reason) and land the spec change before any code commit.
  2. If the decision is significant (cross-service, irreversible, or shapes other services), record it in ``projects/$proj/docs/adr/ADR-<scope>-XXX-<slug>.md`` and PAUSE until ACCEPTED.
  3. If the decision is reversible and local (single class / single endpoint), implement with an inline comment citing the choice + one-line reason and file a follow-up ``tasks/ready/`` task to backfill the architecture.md update.
[REFERENCE] CLAUDE.md § Layer Rules + platform/architecture-decision-rule.md
"@
            Write-Block $stanza
            }
        }
    }

    if ($relFromRoot -match '^projects/(?<proj>[^/]+)/specs/services/(?<svc>[^/]+)/architecture\.md$') {
        $proj = $matches['proj']
        $svc  = $matches['svc']
        # Resolve the post-edit content. For Write, $newString IS the full file content.
        # For Edit, simulate by replacing $oldString with $newString in the existing file (if any).
        $simContent = ""
        $absFile = Join-Path $repoRoot $relFromRoot
        if ($data.tool_name -eq 'Write' -or ($data.tool_input -and $data.tool_input.content)) {
            $simContent = $newString
        } elseif (Test-Path $absFile -PathType Leaf) {
            $existing = Get-Content -Raw -Encoding UTF8 -Path $absFile -ErrorAction SilentlyContinue
            if ($existing -and $oldString -and $newString) {
                if ($existing.Contains($oldString)) {
                    $simContent = $existing.Replace($oldString, $newString)
                } else {
                    # CRLF/LF normalize fallback — Edit tool delivers LF-normalized oldString
                    # while the on-disk file may be CRLF. Raw .Contains() then misses and
                    # simContent silently falls back to $existing, hiding newly-added Service
                    # Type headers from HARDSTOP-10 detection (4-instance trigger closure
                    # MONO-083 + MONO-093 + MONO-095 + MONO-101 → TASK-MONO-102).
                    $existingNorm = $existing -replace "`r`n", "`n"
                    $oldNorm      = $oldString -replace "`r`n", "`n"
                    $newNorm      = $newString -replace "`r`n", "`n"
                    if ($existingNorm.Contains($oldNorm)) {
                        $simContent = $existingNorm.Replace($oldNorm, $newNorm)
                    } else {
                        $simContent = $existing
                    }
                }
            } elseif ($existing) {
                $simContent = $existing
            } else {
                $simContent = $newString
            }
        } else {
            $simContent = $newString
        }

        # Load valid Service Type catalog from platform/service-types/INDEX.md
        $stCatalog = @()
        $stIndexPath = Join-Path $repoRoot "platform/service-types/INDEX.md"
        if (Test-Path $stIndexPath -PathType Leaf) {
            $stIndex = Get-Content -Raw -Encoding UTF8 -Path $stIndexPath -ErrorAction SilentlyContinue
            if ($stIndex) {
                $stCatalog = [regex]::Matches($stIndex, '`([a-z][a-z0-9-]+)`') |
                    ForEach-Object { $_.Groups[1].Value } |
                    Where-Object { $_ -match '^(rest-api|event-consumer|batch-job|grpc-service|graphql-service|ml-pipeline|frontend-app|identity-platform)$' } |
                    Sort-Object -Unique
            }
        }
        # Fallback to known catalog if INDEX parse missed
        if (-not $stCatalog -or $stCatalog.Count -eq 0) {
            $stCatalog = @('rest-api', 'event-consumer', 'batch-job', 'grpc-service', 'graphql-service', 'ml-pipeline', 'frontend-app', 'identity-platform')
        }

        # Heuristic: architecture.md MUST contain a "Service Type" header (or `**Service Type**`) followed
        # within the next ~10 lines by one of the valid catalog values.
        $hasValidType = $false
        if ($simContent -match '(?im)(?:^#+\s*Service\s+Type|\*\*Service\s+Type\*\*\s*[:|])') {
            $matchedSection = $matches[0]
            # Look for any catalog value in the section trailing 600 chars
            $idx = $simContent.IndexOf($matchedSection, [StringComparison]::OrdinalIgnoreCase)
            if ($idx -ge 0) {
                $tail = $simContent.Substring($idx, [Math]::Min(600, $simContent.Length - $idx))
                foreach ($t in $stCatalog) {
                    if ($tail -match "\b$([regex]::Escape($t))\b") {
                        $hasValidType = $true
                        break
                    }
                }
            }
        }

        if (-not $hasValidType) {
            $stanza = @"
[VIOLATION] HARDSTOP-10: Service Type is undeclared or not in ``platform/service-types/INDEX.md`` catalog at ``$relFromRoot`` (post-edit content does not declare a recognised Service Type).
[WHY] Service Type is the orthogonal axis (independent of domain/trait) that determines which ``platform/service-types/<type>.md`` file is loaded per the Required Workflow — without it, the type-specific rule layer is empty and the session would proceed with no service-type guidance.
[REMEDIATION] Choose one:
  1. Declare the Service Type in ``$relFromRoot`` under the standard "Service Type" header, choosing one of: ``$(($stCatalog -join '`, `'))``.
  2. If the existing service-type catalog has no fit, open ``tasks/ready/TASK-MONO-XXX-add-service-type-<name>.md`` proposing the new type with a ``platform/service-types/<new-type>.md`` file + INDEX update; PAUSE until landed.
  3. If the service is genuinely typeless (e.g. a test fixture or non-service shared module), reframe — it should not be under ``specs/services/`` in the first place.
[REFERENCE] CLAUDE.md § Required Workflow step 7 + platform/service-types/INDEX.md
"@
            Write-Block $stanza
        }
    }

    # No trigger fired — allow the tool call silently.
    exit 0
}
catch {
    # Fail-open: any hook crash allows the tool call (matches existing hooks' posture).
    exit 0
}
