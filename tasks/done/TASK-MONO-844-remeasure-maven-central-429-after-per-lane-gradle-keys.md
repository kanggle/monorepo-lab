# Task ID

TASK-MONO-844

# Title

⏳ SCHEDULED — DO NOT START before 2026-12-02 UTC · 레인별 gradle-home 키(`TASK-MONO-843`) 머지 뒤 7일 동안 Maven Central 429 실패가 줄었는지 다시 센다

# Status

done

# Owner

monorepo

# Task Tags

- ci
- measurement

---

> **분석 모델:** Opus 5.5 / **구현 권장:** Sonnet 5.5 (측정 · 기록 — 코드 변경 없음이 기본)
> 기안 2026-11-25 UTC. 출처: `TASK-MONO-843` AC-5(«머지 뒤 7일 동안 429 실패 잡 수를 다시 센다»)의 이관.

# Dependency Markers

- 선행: `TASK-MONO-843`(done — impl `4c93b21e1`, 머지 2026-11-25T14:13:19Z).

# Goal

843 은 재사용 워크플로 레인들이 gradle-home 캐시 키 하나를 공유해 자기 의존성을 매번 다시 받다가 Maven Central 429 를 맞는 것을 고쳤다. 머지 당일 같은 sha 재실행에서는 «새 의존성 항목을 저장한 레인» 이 14/14 → 0/14 로 줄었다. 그러나 그것은 **정확 키 복원**으로 잰 값이다. 평소 실행(새 sha → 같은 레인의 최신 항목을 접두어로 복원)에서도 그런지, 그리고 429 자체가 줄었는지는 아직 아무도 재지 않았다.

기준: 2026-11-23 21:01Z ~ 11-25 사흘에 429 실패 잡 **11**(`main` 최종 실패 6), CI · Nightly 224 런.

# Scope

## In Scope

1. **AC-0 — 날짜 게이트 + 전제 확인(검증 후 실행):**
   - 오늘(UTC, `date -u +%F`)이 2026-12-02 이상인가. 아니면 멈춘다(소유자가 조기 착수를 요청하면 예외).
   - `_integration.yml` · `_platform-e2e.yml` 에 `GRADLE_BUILD_ACTION_CACHE_KEY_JOB_INSTANCE` 가 아직 있는가(되돌려졌으면 측정 대상이 없다 — 그 사실을 적고 닫는다).
2. 2026-11-25T14:13Z ~ 측정 시점의 CI · Nightly 런 전부에서:
   - (a) `status code 429` 를 포함한 실패 잡 수(최종 실패 · 재실행으로 통과 구분). 런 수와 함께.
   - (b) 재사용 레인 잡이 **복원한 것과 다른** `gradle-dependencies-v1-*` 항목을 저장한 비율(843 의 단위). 의존성 버전을 올린 커밋 직후는 정당하게 새 항목이 생기므로 그 런은 따로 표시한다.
   - (c) gradle-home 복원이 OS 단계까지 내려간 잡 수(= 레인 자기 항목도, 같은 job id 의 형제도 없었다 — 캐시 축출 신호). `actions/cache/usage` 값.
3. 결과에 따라:
   - 429 0 이고 (b) 가 낮다 → 기록하고 닫는다.
   - 429 가 남는다 → 그 수치로 **미러 저장소 추가 여부를 소유자에게 묻는다**(공급망 결정 — 에이전트가 구현하지 않는다).
   - (c) 가 0 이 아니다 → 캐시 한도 축출 후속 티켓.

## Out of Scope

- 미러 추가 구현(소유자 결정 전).
- 재사용 워크플로가 아닌 잡(`build-and-test` · `*-boot-jars`) — 843 실측에서 429 0. 여기서 429 가 보이면 수치만 기록.

# Acceptance Criteria

- [x] AC-0: 날짜 게이트(UTC)와 설정 존속을 확인해 기록한다.
- [x] AC-1: In Scope 2 의 (a)(b)(c) 를 숫자 · 런 범위 · 명령과 함께 Implementation Evidence 에 적는다. (b) 의 단위는 843 과 같게(«레인 수» — 파일 수 아님).
- [x] AC-2: In Scope 3 의 분기 중 하나를 실행한다 — 닫음 / 소유자 질문(질문한 사실과 답) / 후속 티켓 번호. → **닫음** (아래 § AC-2).

# Related Specs

- `tasks/done/TASK-MONO-843-shared-gradle-home-key-sends-lanes-to-maven-central-429.md`(기전 · 기준값 · 단위 정정)

# Related Contracts

- 없음.

# Edge Cases

- 측정 창에 레인이 돈 런이 적으면(문서만 바뀐 push 는 레인을 건너뛴다) 숫자가 작다 — 런 수를 함께 적고 «0 = 개선» 으로 바로 읽지 않는다(843 이 본 창은 하루 127~163 런이었다).
- `gh run list` 는 기본 20개 — `--limit` · `--created` 를 명시한다.
- 날짜는 UTC 로 적는다(KST 호스트).

# Failure Scenarios

- 429 0 을 «고쳐졌다» 로 읽는데 실제로는 Maven Central 쪽 한도 정책이 풀린 것일 수 있다 — (b) 가 그 둘을 가른다: 우리 쪽 다운로드가 줄었는지는 (b) 로만 보인다.

# Test Requirements

- 측정 · 기록.

# Definition of Done

- AC 전부 · 머지 · 4-dim close.

---

# Implementation Evidence (2026-12-02 UTC)

## AC-0 — 날짜 게이트 + 설정 존속

- `date -u` = `Wed Dec  2 14:51:27 UTC 2026` ≥ 2026-12-02 ✅ (843 머지 `2026-11-25T14:13:19Z` + 7일 = `12-02T14:13Z` 이후).
- `GRADLE_BUILD_ACTION_CACHE_KEY_JOB_INSTANCE` 존속 ✅ — `.github/workflows/_integration.yml:79` (`${{ inputs.artifact-name }}`) · `_platform-e2e.yml:112` (`${{ inputs.report-artifact }}`).

## 측정 범위 · 명령

- 창: `2026-11-25T14:13:00Z` ~ 측정 시점(`2026-12-02T14:52Z`). 창 안 마지막 런 = `2026-12-01T08:51Z`.
- `gh run list --created ">=2026-11-25T14:13:00Z" --limit 2000 --json databaseId,workflowName,event,headBranch,headSha,conclusion,status,createdAt,attempt` → **43 런**(전 워크플로) — CI **15** · Nightly E2E **14** · Federation Hardening E2E(nightly) **6** · Vercel deploy hooks 8. 결론은 **전부 success**. attempt 2 는 둘: `45631689699`(843 머지 런 — 843 AC-2 가 일부러 다시 돌린 것) · `45669608598`(`c896c19f6`, 아래 (a)).
- 잡: 각 런 · 각 attempt 마다 `gh api repos/{owner}/{repo}/actions/runs/<id>/attempts/<n>/jobs` → 고유 잡 **1,457**(실패 **1**). 🔴 «실패한 잡만 재실행» 의 attempt 2 는 재실행하지 않은 잡을 **새 job id 로 복사해** 돌려준다(로그가 ms 까지 같다) — job id 로 중복을 빼면 안 빠진다. `(run, name, started_at)` 으로 뺐다.
- 재사용 레인 잡 = 이름이 `… / integration` 또는 `… / e2e` 로 끝나고 skipped 가 아닌 잡 → 고유 **113**. 각 로그(`gh api repos/{owner}/{repo}/actions/jobs/<id>/logs`)에서 `gradle-home-v1` · `gradle-dependencies-v1` · `status code 429` · `Too Many Requests` 줄만 뽑아 분류했다. 그 줄의 모양은 여섯 가지가 전부였다(`Restored cache entry with key` 252 · `Cache hit for:` 159 · `Saved cache entry with key` 96 · `Cache hit for restore-key:` 93 · `Cache hit occurred on the cache key … not saving cache.` 33 · `Failed to save cache entry … ReserveCacheError` 9 — attempt 복사본 포함 126 로그 기준) — 분류기가 모르는 모양은 없다.
- 🔴 창의 런 수가 기준 창보다 **훨씬 적다**: 기준 = 11-23 21:01Z ~ 11-25 사흘 CI · Nightly **224 런**(하루 ≈75). 이 창 = 7일 CI · Nightly **29 런**(하루 ≈4, + Federation 6). 레인이 실제로 돈 CI push 런은 **3**(`4c93b21e1` · `c896c19f6` · `1f043aef9`)뿐이다 — 나머지 main push 는 tasks/ 만 바꿔 레인을 건너뛰었다. 그래서 아래 숫자는 **«0 = 개선» 으로 단독으로 읽지 않는다**(Edge Cases).

## AC-1 (a) — 429 실패 잡

- `status code 429` 를 포함한 **실패 잡 = 0** (최종 실패 0 · 재실행으로 통과 0).
- 창 안의 유일한 실패 잡 = `45669608598` attempt 1 의 `Integration (ecommerce A, Testcontainers) / integration` (job `139401146740`) — 원인은 `org.postgresql.util.PSQLException: Connection to localhost:32770 refused`(Testcontainers Postgres 연결 거부 → batch-worker `integrationTest` FAILED). 로그 59,917줄 중 `status code 429|Too Many Requests` **0**. attempt 2 에서 통과.
- 덤: 통과한 레인 잡까지 포함한 113 로그 전체에서 `status code 429|Too Many Requests` 줄 **0** (Gradle 내부 재시도로 흡수된 429 도 로그에 없었다). 재사용 레인이 아닌 잡(`build-and-test` · `*-boot-jars`)은 전부 통과라 로그를 열지 않았다(Out of Scope).

## AC-1 (b) — 복원과 다른 `gradle-dependencies-v1-*` 항목을 저장(시도)한 레인

단위는 843 과 같다: 잡이 **복원한 것과 다른** 의존성 항목 키를 저장하려 한 레인(성공 `Saved cache entry …` + 경합에 진 `Failed to save cache entry … key: gradle-dependencies-v1-…` 둘 다). 🔴 첫 집계는 `Saved` 만 세어 843 머지 런을 **7/14** 로 냈다 — 843 기록 14/14 와 안 맞아 원문을 열어 보니 레인들이 `ReserveCacheError`(같은 내용 해시를 다른 레인이 먼저 예약)로 끝나 있었다. 그것도 «새로 받은 레인» 이므로 술어를 고쳤다.

| 런 부류 | 런 | 레인 잡 | 새 항목 저장 레인 | gradle-home 복원 단계 |
|---|---|---|---|---|
| 843 머지 런 `4c93b21e1` a1 (CI) | 1 | 14 | **13** | sibling 14 |
| 843 머지 런 `4c93b21e1` a1 (Nightly) | 1 | 3 | 2 | sibling 3 |
| 843 머지 런 `4c93b21e1` a2 (CI, 843 AC-2) | 1 | 14 | 0 | exact 14 |
| **의존성 변경** `c896c19f6` a1 (CI — 845 가 `libs/java-common/build.gradle` +8) | 1 | 14 | **5** | own-lane 14 |
| 의존성 변경 `c896c19f6` a1 (Nightly) | 1 | 3 | 0 | own-lane 3 |
| 의존성 변경 `c896c19f6` a2 (CI, 재실행 1잡) | 1 | 1 | 0 | exact 1 |
| 의존성 변경 PR `3ec892f50` (CI, PR = read-only) | 1 | 14 | 0 ⚪ | own-lane 14 |
| **평소** main push (CI `1f043aef9`) | 1 | 14 | **1** ↓ | own-lane 14 |
| **평소** main push (Nightly) | 6 | 18 | **0** | own-lane 18 |
| **평소** schedule (Nightly) | 6 | 18 | **0** | exact 18 |

- **평소 런(843 머지 런 · 의존성 변경 런 제외): 1 / 50 레인**, 그 1 도 의존성 변경의 꼬리다 — `1f043aef9` 의 `ecommerce A` 는 `c896c19f6` a1 에서 **실패**해 845 의 새 의존성을 저장하지 못했고(a2 는 a1 의 gradle-home 을 정확 키로 복원해 «not saving cache»), 그다음 main 런에서 처음 `…5e3a25bb` 를 저장했다(복원 `…d7a2bb3a` = 843 머지 런에서 자기가 저장한 항목). 의존성 변경 없이 새 항목을 만든 평소 레인 = **0 / 50**.
- 843 이 재지 않은 것 — **새 sha 에서 접두어 복원이 같은 레인의 최신 항목을 고르는가**: 843 머지 런 뒤 접두어로 복원한 레인 잡 **63/63** 이 자기 레인(`integration[<자기 artifact>]`) 항목을 골랐다. 형제(`sibling`)로 내려간 것은 843 머지 런 자신(키 분리 첫 실행, 843 이 예상한 그대로)의 17 뿐이다.
- 의존성 변경 런의 5/14 는 정당하다(Scope 2(b) 의 «따로 표시» 대상) — 새 의존성이 필요한 레인만 새로 받았다.
- ⚪ PR 런은 `cache-read-only` 라 저장을 시도하지 않는다 ⇒ 이 단위로는 **구조적으로 0** 이고, PR 레인이 받았는지는 이 단위로 보이지 않는다. 그래서 위 «평소» 분모는 main(push · schedule) 런뿐이다.
- 🔵 843 머지 런 CI 값은 이 술어로 **13/14** — 843 기록 14/14 와 1 차이. 빠진 레인 = `Integration (inventory + inbound + gateway-service)`: 공유 항목 `…408634a6` 를 복원했는데 새 항목을 만들지 않았다(공유 키의 마지막 저장자가 이 레인이어서 이미 자기 의존성을 다 담고 있었던 것으로 보인다 — 🔴 추론). 결론 방향은 같다; `done/` 의 843 은 고치지 않는다.

## AC-1 (c) — OS 단계까지 내려간 gradle-home 복원 · 캐시 사용량

- 113 레인 잡의 gradle-home 복원 단계: exact **33** · own-lane **63** · sibling **17**(전부 843 머지 런) · **OS 단계 0 · 미스 0**. ⇒ 축출 신호 **0**.
- `gh api repos/{owner}/{repo}/actions/cache/usage` (2026-12-02T15:13Z) = **10,863,065,494 B (≈10.86 GB) · 530 항목**. 843 시점(11-25 13:4xZ) = 10.68 GB · 1,145 항목. 크기는 그대로 한도(10 GB) 근처인데 **항목 수가 절반 이하**로 줄었다 = LRU 가 옛 항목을 밀어내는 중. 🔴 그래도 이 창에서 레인 자기 항목이 밀려난 사례는 0 이다(위 OS 단계 0). 런이 적은 창이라 압력도 작았다 — 런이 다시 늘면 이 칸이 먼저 움직일 것이다.

## AC-2 — 분기: **닫는다**

- In Scope 3 의 첫 분기(«429 0 이고 (b) 가 낮다 → 기록하고 닫는다»)에 해당한다: (a) 429 실패 잡 **0** · (b) 평소 런 **0/50**(의존성 변경 꼬리 포함 1/50, 기준 843 a1 13~14/14) · (c) OS 단계 **0**.
- 미러 질문(소유자) — **하지 않음**: 429 가 0 이다.
- 축출 후속 티켓 — **기안하지 않음**: (c) 가 0 이다.
- 🔴 Failure Scenarios 대조: 이 창의 하루 런 수는 기준 창의 약 1/18(≈4 vs ≈75)이라 **429 0 만으로는** «우리가 고쳤다» 와 «요청이 적었다» 를 못 가른다. 가르는 것은 (b) 다 — 평소 레인이 의존성을 다시 받지 않는다(0/50, 접두어 복원 63/63 이 자기 레인). 레인당 다운로드가 «런마다» 에서 «의존성이 바뀔 때만» 으로 줄었다는 것은 런 수와 무관하게 성립한다. 런이 폭증하는 주에 429 가 다시 보이면, 그때의 (b) 를 같은 술어로 다시 재면 원인 쪽을 가를 수 있다.

# Closure Evidence

4-dim (2026-12-02 UTC):
- (a) `gh pr view 4724` → `MERGED` 2026-12-02T16:26:39Z, squash `a2128450c`.
- (b) `origin/main` tip = `a2128450c`.
- (c) 머지 전 `statusCheckRollup` — `SUCCESS=6` · `SKIPPED=69` · 실패 0. 필수 넷(`changes` · `INDEX queue drift …` · `Task ID collision …` · `Walkthrough limitation ledger drift …`) 모두 SUCCESS(tasks/ 를 건드린 PR 이라 넷 다 실제로 돌았다).
- (d) AC 를 동사대로:
  - AC-0 ✅ 날짜(UTC)와 설정 존속을 «확인해 기록» — § AC-0.
  - AC-1 ✅ (a)(b)(c) 를 숫자 · 런 범위 · 명령과 함께 적음, (b) 단위 = 843 과 같은 레인 수 — § AC-1.
  - AC-2 ✅ 분기 «실행» = 닫음(미러 질문 없음 · 축출 후속 티켓 없음, 이유 = (a) 0 · (c) 0) — § AC-2.
