# RLS 긴급 보안 사고 대응 — 최종 보고서

- **적용 일시(운영 DB)**: 2026-08-13, 사용자가 Supabase SQL Editor에서 4단계에 걸쳐 직접 실행
- **재현 가능한 SQL**: `db/migrations/2026-08-13_rls_security_incident_remediation.sql`
- **적용 전 상태 스냅샷**: **보관하지 않음.** 각 단계 실행 직전 조회(PRE-CHECK) 결과를 별도 파일로 저장하지 않았다 — 이후 어떤 비교도 "현재 상태에서 역산"이 아니라 그때그때 실측한 값만 근거로 삼았다.

## 1. 왜 발생했는가

- `db/migrations/README.md`(구버전)에 "신규 테이블은 anon/authenticated SELECT만, 별도 RLS 정책은 두지 않는다"는 문구가 컨벤션으로 명시돼 있었음.
- 일부 마이그레이션에 "RLS를 켜면 service_role 쓰기가 막힌다"는 **기술적으로 틀린 전제**의 주석이 반복됨(실제로는 service_role이 RLS를 항상 우회).
- `crew_list_view`는 마이그레이션 이력 밖에서 최소 1회 이상 재정의된 것으로 추정되며, `set_crew_organization` 함수도 마이그레이션 파일엔 "SECURITY DEFINER 미사용"이라 적혀 있으나 실DB는 DEFINER — 코드-실DB 드리프트가 이번 조사에서 2건 실측 확인됨.

## 2. 조사·적용 범위

| 대상 | 개수 | 내용 |
|---|---|---|
| PHASE 1 | 129개 테이블 | anon/authenticated 파괴적 권한(INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER) 회수 |
| PHASE 2 | `admin_users` 1개 | anon SELECT 차단 + authenticated 본인 행(`id=auth.uid()`)만 |
| PHASE 3 | 122개 | 119개 RLS 활성화(서버 전용, 정책 없음) + `activity_types`/`weeks` 공개 SELECT 정책 |
| PHASE 4 | `crew_list_view` 1개 | anon/authenticated 전권(7종) 회수 |

`admin_crew_list_view`는 조사만 하고 변경하지 않았다(현재 이미 안전한 상태로 확인됨, 아래 6절 및 별도 backlog 참고).

## 3. 실DB ↔ migration 파일 일치 확인 (요청 4번)

**직접 diff 쿼리를 다시 실행하지는 않았다** — 대신 이 파일 작성 직전까지 사용자가 SQL Editor에서 실행해 전달한 아래 실측 결과들을 이 migration 파일의 각 PHASE와 1:1 대조했다:

- PHASE 1·3: Stage 2 최종 매트릭스 쿼리(129개 테이블의 `rls_enabled`/`anon_privileges`/`authenticated_privileges`/`policy_count`/`policy_names`) 결과 — 119개는 anon/authenticated `(none)`·policy 0, `activity_types`/`weeks`는 anon/authenticated `SELECT`·policy 1개, 전부 이 파일의 PHASE 1·3 문장과 일치.
- PHASE 2: `admin_users` grants 조회(anon `(none)`, authenticated `SELECT`) + `pg_policies`(`admin_users_select_own` 1개) — 일치.
- PHASE 4: `crew_list_view` 적용 전(anon/authenticated 7종) → 적용 후(anon/authenticated 행 자체 소멸, postgres/service_role만 7종 유지) — 일치.

이 대조 방식의 한계: 실행 시점과 이 보고서 작성 시점 사이에 운영 DB가 추가로 바뀌었다면 반영되지 않는다. 완전히 새로운 diff가 필요하면 `db/migrations/2026-08-13_rls_security_incident_remediation.sql`의 각 PHASE를 다시 조회 전용으로 재실행해 대조할 것을 권장한다.

## 4. 실제 HTTP 검증 결과

### 4-1. anon key 직접 REST(제가 curl로 직접 실행)
- 락다운 119개: 전부 `401 permission denied`
- `activity_types`, `weeks`: `200`, 정상 데이터
- `admin_users`: `401`(anon), `authenticated`는 grants 조회로 0건 확인(본인 세션 HTTP 테스트는 아님)
- `crew_list_view`: 적용 전 `200`(730행) → 적용 후 `401`

### 4-2. 일반 사용자 vs mode=test / actAsTestUserId — 동일 DTO 확인
크루 앱(`localhost:3001`)을 로컬로 띄워 `GET /api/cluster4/weekly-cards?userId=<테스트유저>` 를 파라미터 없음(일반) / `&mode=test` / `&actAsTestUserId=<같은유저>` 세 가지로 각각 호출:

| 경로 | HTTP | 비고 |
|---|---|---|
| 일반(파라미터 없음) | 200 | |
| `mode=test` | 200 | 일반과 **응답 키 완전 일치**(코드로 직접 `Object.keys()` 비교) |
| `actAsTestUserId` | 200 | 위와 동일 키 구조 |

사용한 테스트 유저(`8e38d52f-727e-429b-9db3-423cd031d2a5`)는 임의 계정이 아니라 저장소 기존 검증 스크립트(`scripts/browser-verify-detail-log-header-nowrap.ts`)가 이미 사용 중인 `test_user_markers` 등재 계정이다.

### 4-3. demoUserId 경로
`GET /api/profile?demoUserId=<테스트유저>` → `200`, `userId` 직접 조회와 동일한 DTO 구조(`practicalStats`, `badges`, `point` 등).

### 4-4. snapshot 조회
`weekly-cards` 응답 자체가 `cluster4_weekly_card_snapshots`를 1차 원천으로 읽는 경로라, 위 4-2의 세 가지 호출이 곧 snapshot 조회 검증이다 — 전부 정상.

### 4-5. 공개 이력서 비로그인 조회 / 위클리 랭킹
- `GET /api/profile?userId=` (비로그인, 세션 헤더 없음): `200`
- `GET /api/weekly-league?org=encre|oranke|phalanx`: 3개 조직 전부 `200`, `success=true`, 카드 23개씩 반환

### 4-6. service_role 서버 API
`crew_list_view` 소비처 5곳(`/api/crews`, `/api/profile`, `/api/educations` 등, 전부 `createAdminClient()`=service_role 확인됨) — 로컬 서버로 재호출해 전부 `200` 확인.

## 5. 검증하지 않은 것 (의도적으로 실행 안 함)

- snapshot **생성**(재계산 트리거), 주차 공표 생성·재실행 — 운영 데이터를 변경하므로 미실행
- 관리자 계정 실제 생성·수정·삭제 — 대신 코드(`supabaseAdmin` 사용) + service_role 권한 불변 확인으로 대체
- anon/authenticated 실제 INSERT/UPDATE/DELETE 시도 — 권한이 열려있다는 사실 자체로 회수 근거가 충분하다고 판단해 실제 쓰기 테스트는 하지 않음
- authenticated 역할의 실제 로그인 세션 기반 HTTP 테스트 — 로그인 자격정보를 다루지 않는다는 원칙에 따라 권한 레벨(DB grants) 확인으로 대체

## 6. 남은 상태 (별도 backlog로 분리 — `docs/security/2026-08-13-rls-backlog.md` 참고)

- `admin_crew_list_view`: 현재 카탈로그+실HTTP 모두 anon 차단 확인(안전). 조사 중 한 차례(`200`+41행) 관측된 과거 불일치는 원인 미상으로 기록만 함.
- `get_week_status_counts` RPC, SECURITY INVOKER 전환, SELECT GRANT만 남은 5개 테이블, UWP 임시테이블 보존기간, 기본권한(default privileges) 재발방지 — 전부 미적용, 별도 승인 대기.
