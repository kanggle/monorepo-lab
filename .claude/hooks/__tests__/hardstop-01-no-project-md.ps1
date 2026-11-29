# HARDSTOP-01 fixture — file under projects/<name>/ without PROJECT.md ancestor.
. (Join-Path $PSScriptRoot '_helpers.ps1')

# Use a synthetic projects/<orphan>/foo.md path under a temp tree that mimics the repo layout
# without containing a PROJECT.md anywhere on the walk-up path.
$tempRoot = Join-Path $env:TEMP ("hardstop-test-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -Path (Join-Path $tempRoot "projects\orphan-no-projectmd\apps") -ItemType Directory -Force | Out-Null
# Touch a .git and the two monorepo markers so Get-RepoRoot resolves
# (TASK-MONO-846: a bare .git is no longer enough — any git repo would qualify).
New-Item -Path (Join-Path $tempRoot ".git") -ItemType Directory -Force | Out-Null
New-Item -Path (Join-Path $tempRoot "tasks") -ItemType Directory -Force | Out-Null
Set-Content -Path (Join-Path $tempRoot "CLAUDE.md") -Value "fixture" -Encoding UTF8
Set-Content -Path (Join-Path $tempRoot "tasks\INDEX.md") -Value "fixture" -Encoding UTF8

try {
    $tempFile = Join-Path $tempRoot "projects\orphan-no-projectmd\apps\foo.md"
    $output = Invoke-Hook -HookName 'hardstop-detect.ps1' -Payload @{
        tool_name  = 'Edit'
        tool_input = @{
            file_path  = $tempFile
            old_string = 'foo'
            new_string = 'bar baz qux quux corge grault garply waldo fred plugh xyzzy thud'
        }
        cwd        = $tempRoot
    }
    Assert-Stanza -Output $output -ExpectedId 'HARDSTOP-01' -ExpectedDecision 'block'
    "PASS: HARDSTOP-01 positive (no PROJECT.md walking up from projects/orphan/)"

    # Negative case: file path entirely outside any monorepo (no .git/CLAUDE.md+tasks INDEX walking up).
    # The hook should fail-open silently — the monorepo's Hard Stop rules have no jurisdiction here.
    $outsideRoot = Join-Path $env:TEMP ("hardstop-outside-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -Path $outsideRoot -ItemType Directory -Force | Out-Null
    try {
        $outsideFile = Join-Path $outsideRoot "scratch.md"
        $outsideOutput = Invoke-Hook -HookName 'hardstop-detect.ps1' -Payload @{
            tool_name  = 'Write'
            tool_input = @{
                file_path = $outsideFile
                content   = "some scratch content"
            }
            cwd = $outsideRoot
        }
        Assert-Allowed -Output $outsideOutput
        "PASS: HARDSTOP-01 negative (file outside any monorepo, fail-open)"
    }
    finally {
        Remove-Item -Recurse -Force $outsideRoot -ErrorAction SilentlyContinue
    }

    # TASK-MONO-846: a git repo that is NOT the monorepo (`.git/` + CLAUDE.md + projects/<x>/,
    # but no tasks/INDEX.md — measured on an agent-memory repo) is outside jurisdiction.
    # Then the SAME tree plus tasks/INDEX.md must block, so the allow above is shown to turn
    # on that one marker and not on, say, a mistyped path.
    $foreignRoot = Join-Path $env:TEMP ("hardstop-foreign-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -Path (Join-Path $foreignRoot "projects\some-project\memory") -ItemType Directory -Force | Out-Null
    New-Item -Path (Join-Path $foreignRoot ".git") -ItemType Directory -Force | Out-Null
    Set-Content -Path (Join-Path $foreignRoot "CLAUDE.md") -Value "not the monorepo" -Encoding UTF8
    try {
        $foreignFile = Join-Path $foreignRoot "projects\some-project\memory\note.md"
        $foreignPayload = @{
            tool_name  = 'Edit'
            tool_input = @{
                file_path  = $foreignFile
                old_string = 'foo'
                new_string = 'bar baz qux quux corge grault garply waldo fred plugh xyzzy thud'
            }
            cwd = $foreignRoot
        }
        $foreignOutput = Invoke-Hook -HookName 'hardstop-detect.ps1' -Payload $foreignPayload
        Assert-Allowed -Output $foreignOutput
        "PASS: HARDSTOP-01 negative (git repo without monorepo markers is outside jurisdiction)"

        New-Item -Path (Join-Path $foreignRoot "tasks") -ItemType Directory -Force | Out-Null
        Set-Content -Path (Join-Path $foreignRoot "tasks\INDEX.md") -Value "marker" -Encoding UTF8
        $markedOutput = Invoke-Hook -HookName 'hardstop-detect.ps1' -Payload $foreignPayload
        Assert-Stanza -Output $markedOutput -ExpectedId 'HARDSTOP-01' -ExpectedDecision 'block'
        "PASS: HARDSTOP-01 positive (same tree + tasks/INDEX.md marker is the monorepo again)"
    }
    finally {
        Remove-Item -Recurse -Force $foreignRoot -ErrorAction SilentlyContinue
    }
}
finally {
    Remove-Item -Recurse -Force $tempRoot -ErrorAction SilentlyContinue
}
