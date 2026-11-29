# Task ID

TASK-MONO-846

# Title

`hardstop-detect.ps1` 의 `Get-RepoRoot` 가 `.git` 폴더만 보면 **아무 저장소나** 모노레포 루트로 받아들인다 — 모노레포 밖 저장소의 `projects/…` 파일이 HARDSTOP-01 로 막힌다. `.git` 분기에도 모노레포 표지(`CLAUDE.md` + `tasks/INDEX.md`)를 요구한다

# Status

done

# Owner

monorepo

# Task Tags

- hooks
- fix

---

> **분석 모델:** Opus 5.5 / **구현 권장:** Sonnet 5.5 (조건 한 줄 + 픽스처 2개 수정 + 음성 픽스처 1개)
> 기안 2026-11-29 UTC. 출처: 세션 중 실측 — 에이전트 메모리 폴더(`~/.claude`)를 git 저장소로 만든 직후, 그 안의 `projects/<이름>/memory/*.md` 편집이 전부 HARDSTOP-01 로 막혔다.

# Dependency Markers

- 선행: 없음.
- 관련: `TASK-MONO-405`(훅 픽스처를 CI 에서 Windows PowerShell 5.1 로 돌린다 — 이 티켓의 픽스처도 그 잡이 돌린다).
- 후속 없음.

# Goal

## 실측 (2026-11-29 UTC)

- 모노레포 세션에서, 모노레포 **밖**의 git 저장소(`~/.claude`, 루트에 `.git/` · `CLAUDE.md` · `projects/<이름>/memory/` 가 있고 `tasks/INDEX.md` 는 없음) 안의 파일을 `Edit` 하면:
  ```
  [VIOLATION] HARDSTOP-01: No `PROJECT.md` is locatable walking up from
  `projects/c--Users-…/memory/project_session_handoff_….md` to the repo root.
  ```
  같은 파일 편집이 그 폴더를 `git init` 하기 **전에는** 통과했다(같은 세션, 같은 훅).
- 원인 — `.claude/hooks/hardstop-detect.ps1`:
  - `:38` `if (Test-Path (Join-Path $dir ".git") -PathType Container) { return $dir }` — `.git` **폴더**만 있으면 어떤 저장소든 루트로 돌려준다.
  - `:39-43` 의 다른 분기는 «`CLAUDE.md` 와 `tasks/INDEX.md` 가 함께 있는 곳 = 모노레포 루트» 를 확인한다. `.git` 분기는 이 확인을 건너뛴다.
  - `:96-99` 주석은 *«File is entirely outside any monorepo — hook has no jurisdiction. Fail open.»* — 의도는 «모노레포 밖은 관할 없음» 인데, `.git` 분기 때문에 **모든 git 저장소가 관할 안**이 된다.
  - 그 결과 `:250` `$relFromRoot -match '^projects/'` 가 남의 저장소의 `projects/` 에 걸리고, `PROJECT.md` 를 못 찾아 HARDSTOP-01. 같은 착각으로 남의 저장소의 `libs/` · `CLAUDE.md` · `platform/` 도 `:110` 공유 경로 패턴(HARDSTOP-03)에 들어간다.
- 저장소 안의 다른 훅은 `Get-RepoRoot` 를 쓰지 않는다(`.claude/hooks/*.ps1` 에서 정의·호출 = 이 파일 하나).
- 픽스처 중 «`.git` 폴더만 만든 임시 트리» 에 기대는 것: `__tests__/hardstop-01-no-project-md.ps1:9` · `__tests__/hardstop-body-canonical-sync.ps1:20` — 2개.
- 🔵 worktree 의 `.git` 은 폴더가 아니라 **파일**이라 `:38` 에 안 걸리고 이미 `:39-43` 표지 분기로 루트가 잡힌다 — 그 경로는 이 수정으로 바뀌지 않는다.

## 목표

모노레포 표지(`CLAUDE.md` + `tasks/INDEX.md`)가 없는 git 저장소의 파일에는 이 훅이 **관할 없음(fail-open)** 으로 아무것도 출력하지 않는다. 모노레포 안의 판정은 하나도 바뀌지 않는다.

# Scope

## In Scope

1. **AC-0 실측 먼저**: 위 «실측» 의 행 번호 · `Get-RepoRoot` 호출처 수 · `.git` 폴더에 기대는 픽스처 수를 `origin/main` 에서 다시 센다(바뀌었으면 그 수로).
2. `Get-RepoRoot` 의 `.git` 분기가 모노레포 표지를 확인하게 한다. 표지 판별은 `:39-43` 과 **같은 술어 하나**를 함수로 빼서 두 분기가 함께 쓴다(두 벌로 두면 한쪽만 고쳐진다). 표지가 없는 `.git` 저장소에서는 `$null` — 더 위로 걷지 **않는다**(모노레포 안에 다른 저장소를 클론해 둔 경우, 그 저장소는 모노레포 규칙의 대상이 아니다).
3. 픽스처 2개(`hardstop-01-no-project-md.ps1` · `hardstop-body-canonical-sync.ps1`)의 임시 트리에 표지 두 파일을 더한다 — 양성 케이스가 **계속 빨강**이어야 한다.
4. **음성 픽스처 추가**: `.git/` + `CLAUDE.md` + `projects/<이름>/memory/x.md` 만 있고 `tasks/INDEX.md` 가 없는 임시 트리 → 출력 없음(Allowed). 같은 트리에 `tasks/INDEX.md` 를 더하면 HARDSTOP-01 로 **막히는 것**까지 같은 픽스처에서 확인(술어가 표지 하나에만 반응함을 보인다).
5. bite: 2 의 수정을 되돌린(`.git` 분기를 옛 한 줄로) 트리에서 4 의 음성 케이스가 **빨강**이 되는 것을 확인하고 기록한다 — 되돌린 줄이 실제로 들어갔는지 `grep` 으로 먼저 본다.

## Out of Scope (근거)

- 훅을 macOS / `pwsh` 에서 돌게 하는 일 — 소유자가 2026-11-29 «모노레포는 Windows 에 둔다» 로 정했다. 픽스처 하네스의 `cmd /c`(`_helpers.ps1:24`)도 그대로.
- 다른 훅의 경로 판별 — 위 실측대로 `Get-RepoRoot` 사용처는 이 파일뿐이다.

# Acceptance Criteria

- **AC-0** — In Scope 1 의 재집계를 Implementation Evidence 에 적는다.
- **AC-1** — 표지 없는 git 저장소의 `projects/<x>/…` 편집 → 훅 출력 없음(음성 픽스처 PASS).
- **AC-2** — 같은 트리 + `tasks/INDEX.md` → HARDSTOP-01 block(같은 픽스처 PASS).
- **AC-3** — 기존 픽스처 전부 PASS — `run-all.ps1` 로컬 rc=0 **과** CI 의 hook fixture 잡 SUCCESS.
- **AC-4** — bite 기록(되돌린 트리에서 AC-1 케이스 빨강 · 되돌림이 들어갔다는 `grep` 출력 포함).
- **AC-5** — 실제 재현: 수정이 들어간 훅으로, 모노레포 밖 git 저장소 안의 `projects/<x>/memory/*.md` 를 `Edit` 해 막히지 않음을 확인(Evidence 에 경로와 결과).

# Related Specs

- `platform/hardstop-rules.md` § HARDSTOP-01
- `CLAUDE.md` § Hard Stop Rules (훅이 자동으로 내는 트리거 목록)

# Related Contracts

- 없음(훅 내부 판정).

# Edge Cases

- **worktree**: `.git` 이 파일이다 → 표지 분기로 잡힌다. 수정 전후 동일해야 한다(기존 worktree 관련 픽스처가 지킨다).
- **모노레포 안에 클론한 다른 저장소**: 그 저장소의 `.git/` 에서 멈추고 `$null` — 바깥 모노레포로 올라가 판정하지 않는다.
- **표지 중 하나만 있는 저장소**(`CLAUDE.md` 만 있는 흔한 경우): 관할 없음.

# Failure Scenarios

- 표지 판별을 두 분기에 따로 쓴다 → 한쪽만 바뀌어 다시 갈라진다. Guard: In Scope 2(함수 하나).
- 픽스처 2개에 표지를 안 더한다 → 양성 케이스가 «출력 없음» 이 되어 **빨강** — 이건 정상적으로 실패한다(놓칠 수 없다).
- 음성 픽스처만 더하고 bite 를 안 한다 → 음성 케이스가 다른 이유(예: 경로 오타)로 초록일 수 있다. Guard: AC-4 · AC-2(같은 트리에서 표지 하나로 판정이 뒤집힘).

# Implementation Evidence

(2026-11-29 UTC, Windows PowerShell 5.1)

- **AC-0 재집계** (`origin/main` = `5ee82e9aa`): 원인 줄 `hardstop-detect.ps1:38` · 표지 분기 `:39-43` · fail-open 주석 `:96-99` · `^projects/` `:250` — 기안과 같음. `Get-RepoRoot` 정의·호출은 이 파일 하나(`.claude/hooks/*.ps1` grep: 정의 `:33` · 호출 `:95`). `.git` 폴더에 기대는 픽스처 = 2개(`hardstop-01-no-project-md.ps1:9` · `hardstop-body-canonical-sync.ps1:20`) — 같음.
- **수정**: 표지 술어를 `Test-MonorepoRoot`(`CLAUDE.md` + `tasks/INDEX.md`) 하나로 빼고 `Get-RepoRoot` 의 두 분기가 함께 쓴다. `.git` 폴더 + 표지 없음 → `$null`(더 위로 걷지 않음).
- **픽스처**: 위 2개 임시 트리에 표지 두 파일 추가. `hardstop-01-no-project-md.ps1` 에 케이스 2개 — ① `.git/` + `CLAUDE.md` + `projects/some-project/memory/note.md`(표지 `tasks/INDEX.md` 없음) → Allowed ② 같은 트리 + `tasks/INDEX.md` → HARDSTOP-01 block. 새 픽스처 파일은 만들지 않았다(`run-all.ps1` 목록 불변).
- **AC-1 · AC-2 · AC-3(로컬)**: `run-all.ps1` **rc=0**, `All fixtures PASS`, `PASS:` 82줄 — 새 줄 `HARDSTOP-01 negative (git repo without monorepo markers is outside jurisdiction)` · `HARDSTOP-01 positive (same tree + tasks/INDEX.md marker is the monorepo again)` 포함. CI 잡 결과는 PR 에서.
- **AC-4 bite**: `.git` 분기를 옛 한 줄로 되돌림 → 주입 확인 `L51: if (Test-Path (Join-Path $dir ".git") -PathType Container) { return $dir }  # BITE-REVERT` → `hardstop-01-no-project-md.ps1` **rc=1** `Expected hook to allow (silent), but got block: [VIOLATION] HARDSTOP-01 … projects/some-project/memory/note.md`. 백업에서 복원(해시 일치 True · 주입 표지 잔존 False) 뒤 같은 픽스처와 `hardstop-body-canonical-sync.ps1` 재실행 rc=0 / rc=0. (복원은 `git checkout` 이 아니라 백업 복사 — 커밋 전 작업분 보호.)
- **AC-5 실제 재현**: 실제 막혔던 파일(`~/.claude/projects/<모노레포 세션 폴더>/memory/project_session_handoff_….md`)에 대한 같은 `Edit` 입력을 두 훅에 직접 넣음 — `main` 의 옛 훅 = `{"decision":"block","reason":"[VIOLATION] HARDSTOP-01 …`, 이 브랜치의 훅 = 출력 없음(Allowed). 세션이 실제로 쓰는 훅은 메인 체크아웃 쪽이라, 머지 뒤 같은 편집이 Edit 도구로 통과하는지 close chore 에서 한 번 더 본다.

# Closure Evidence

4-dim (2026-11-29 UTC):
- (a) `gh pr view 4722` → `MERGED` 2026-11-29T15:12:21Z, squash `1f043aef9`.
- (b) `origin/main` tip = `1f043aef9`.
- (c) 머지 전 `statusCheckRollup`(head `5646917c9`) — `SUCCESS=7` · `SKIPPED=68` · 실패 0. 필수 4개(`changes` · `INDEX queue drift …` · `Task ID collision …` · `Walkthrough limitation ledger drift …`) SUCCESS, `Hook fixtures (Windows PowerShell — the shell the hooks actually run in)` SUCCESS.
- (d) AC 를 동사대로:
  - AC-0 ✅ 재집계 — § Implementation Evidence(기안과 같음).
  - AC-1 ✅ 음성 케이스 PASS(로컬 + CI `Hook fixtures`).
  - AC-2 ✅ 같은 트리 + `tasks/INDEX.md` → HARDSTOP-01 block PASS.
  - AC-3 ✅ 로컬 `run-all.ps1` rc=0 **과** CI `Hook fixtures` SUCCESS — 둘 다.
  - AC-4 ✅ bite 기록(주입 줄 grep · rc=1 · 복원 해시 일치).
  - AC-5 ✅ 머지 뒤 메인 체크아웃 훅(`Test-MonorepoRoot` 3회 등장 확인)으로, 이전에 HARDSTOP-01 로 두 번 막혔던 바로 그 파일(모노레포 밖 저장소의 `projects/<세션 폴더>/memory/project_session_handoff_….md`)을 세션의 `Edit` 도구로 편집 → **통과**.
