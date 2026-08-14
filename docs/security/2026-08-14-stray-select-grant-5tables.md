# SELECT GRANT만 남았던 5개 테이블 정리 — 후속 기록

- **발견 경위**: 2026-08-13 RLS 사고 대응 당시 이미 RLS가 켜져 있어 119개 락다운 대상에는 포함되지
  않았지만, PUBLIC/anon/authenticated에 SELECT 권한만 남아 있던 5개 테이블 — backlog #4로 분리해뒀던 항목.
- **재현 가능한 SQL**: `db/migrations/2026-08-14_stray_select_grant_5tables_revoke.sql`
- **적용 일시(운영 DB)**: 2026-08-14, 위 마이그레이션 파일과 동일한 SQL을 Node 스크립트(`pg` 드라이버)로 직접 실행.
- **대상**: `auth_accounts`, `cluster4_line_point_configs`, `cluster4_roster_card_stats`, `process_point_awards`, `week_confirmations`

## 1. 무엇이 문제였는가 (문제라기보다 정리 대상)

5개 테이블 모두 RLS가 켜져 있고 정책이 0개라, anon/authenticated가 SELECT 권한을 갖고 있어도 실제로는
모든 행이 RLS에 의해 걸러져 빈 배열만 반환되는 상태였다(적용 전 anon key로 직접 REST 호출해 5개 전부
`200`+`[]` 확인). 즉 **지금 당장 데이터가 새고 있던 것은 아니었다.** 다만 나중에 누군가 실수로 이
테이블에 permissive 정책을 하나 추가하면, 이미 열려 있는 SELECT grant 때문에 그 즉시 anon/authenticated
에게 데이터가 노출되는 잠재 위험이 있었다 — "이미 닫힌 문의 손잡이가 그대로 붙어 있는" 상태였다.

## 2. 왜 이 권한이 있었는가 (가설, 미확정)

두 저장소(`vraxium-admin`, `vraxium`)에서 추적하는 모든 `db/migrations/*.sql` 파일을 5개 테이블 이름으로
전수 검색한 결과, **어느 파일에도 이 5개 테이블에 대한 명시적 `GRANT SELECT ... TO anon, authenticated`
문장이 없었다**:

| 테이블 | 원본 migration | 내용 |
|---|---|---|
| `auth_accounts` | `2026-06-04_auth_accounts_google.sql` | `CREATE TABLE` + `ENABLE ROW LEVEL SECURITY`만 있음 |
| `cluster4_line_point_configs` | `2026-07-11_DRAFT_cluster4_line_point_configs.sql` | `CREATE TABLE` + `ENABLE ROW LEVEL SECURITY`, 주석: *"service-role only(기존 cluster4 idiom)"* — 즉 의도 자체가 서비스롤 전용이었다 |
| `cluster4_roster_card_stats` | `2026-06-17_cluster4_roster_card_stats.sql` | `CREATE TABLE` + `ENABLE ROW LEVEL SECURITY`만 있음 |
| `process_point_awards` | `2026-06-15_process_point_awards.sql` | `CREATE TABLE` + `ENABLE ROW LEVEL SECURITY`만 있음 |
| `week_confirmations` | **없음** | 이 저장소의 추적 migration 이력에 `CREATE TABLE` 자체가 존재하지 않음(8/13 사고 대응 파일에만 등장) |

**이 사실로부터 세울 수 있는 가설**: 이 프로젝트의 Supabase DB에 "신규 테이블 생성 시 anon/authenticated에
SELECT를 자동으로 부여하는" default privileges 설정이 있고, 5개 테이블 모두 이 기본값을 그대로 물려받은
것으로 보인다.

**단, 이것은 어디까지나 가설이다.** `pg_default_acl`(어떤 role이 default privilege를 설정해뒀는지)과
각 테이블의 실제 owner를 별도로 조회해 확인하기 전까지는 확정 원인으로 취급하지 않는다 — 사용자 지시에
따라 이번 조치의 근거로도 "명시적으로 부여한 흔적이 없다"는 사실까지만 쓰고, "default privileges 때문"
이라는 인과관계는 이번 문서·migration·backlog 어디에도 확정 서술로 넣지 않았다. 별도 조사는
`docs/security/2026-08-13-rls-backlog.md` #6번 항목에서 계속 추적한다.

## 3. 조사·적용 범위

| 항목 | 내용 |
|---|---|
| 대상 | 5개 테이블 각각의 PUBLIC/anon/authenticated SELECT 권한만 |
| 조치 | 테이블당 `REVOKE SELECT ON TABLE public.<table> FROM PUBLIC, anon, authenticated;` |
| 건드리지 않은 것 | RLS, 정책, 테이블 구조, 데이터, service_role/postgres 권한, 다른 함수·테이블·정책, 8/13·8/14(set_crew_organization, apply_week_open_confirm) 마이그레이션 파일 |
| 안전장치 | 테이블별로 "RLS 활성화=true / 정책 0개 / service_role SELECT·INSERT·UPDATE 보유"를 재확인, 하나라도 다르면 트랜잭션 전체 중단. anon/authenticated가 "지금 SELECT를 갖고 있어야 한다"는 조건은 넣지 않아 재실행해도 안전(idempotent) |

## 4. 적용 전 사전확인 결과 (실측)

| 테이블 | anon SELECT | authenticated SELECT | service_role | RLS | 정책 | anon REST(`GET .../{table}?limit=3`) | 행수 |
|---|---|---|---|---|---|---|---|
| `auth_accounts` | true | true | true(전체) | true | 0 | `200` + `[]` | 7 |
| `cluster4_line_point_configs` | true | true | true(전체) | true | 0 | `200` + `[]` | 58 |
| `cluster4_roster_card_stats` | true | true | true(전체) | true | 0 | `200` + `[]` | 732 |
| `process_point_awards` | true | true | true(전체) | true | 0 | `200` + `[]` | 1,479 |
| `week_confirmations` | true | true | true(전체) | true | 0 | `200` + `[]` | 0 |

**사용처(두 저장소 전수 확인)**:
- `auth_accounts`: admin `lib/adminApplicantData.ts`(supabaseAdmin) / 크루앱 `lib/auth-account-access.ts`(Google 로그인 연동, 호출부 2곳 모두 `supabaseAdmin` 주입 확인)
- `cluster4_line_point_configs`: admin `lib/adminLinePointConfigsData.ts`(supabaseAdmin) / 크루앱 0건
- `cluster4_roster_card_stats`: admin `lib/`·`scripts/` 다수(대표 파일 다수 supabaseAdmin 확인) / 크루앱 0건
- `process_point_awards`: admin `lib/`·`scripts/` 다수(대표 파일 다수 supabaseAdmin 확인) / 크루앱 0건
- `week_confirmations`: admin 0건 / 크루앱 `app/(host)/api/cluster4/week-confirmations/route.ts`(`createAdminClient()` 확인)

**GraphQL/API 스키마 노출**: 8/13 Advisor 조사에서 5개 전부 `pg_graphql_anon_table_exposed`/
`pg_graphql_authenticated_table_exposed`로 이미 확인됨(테이블·컬럼 구조는 노출되나 데이터는 RLS로 차단).

## 5. 운영 DB 적용 결과 (실측)

- 마이그레이션 트랜잭션 COMMIT 성공(가드 통과 — 5개 테이블 전부 RLS=true, 정책=0, service_role 권한 보유 확인).
- **적용 후 grants 재조회**: 5개 테이블 전부 `postgres`, `service_role` 두 role만 남음. anon/authenticated 행 없음.
- **`has_table_privilege`**: 5개 전부 `anon_select=false`, `authenticated_select=false`, `service_role_select/insert/update=true`, `postgres_select=true`.
- **anon REST 재호출**: 5개 전부 **`HTTP 401`**, 응답 본문 **`{"code":"42501","message":"permission denied for table <table>"}`**.
- **RLS/정책 불변**: 5개 전부 `rls_enabled=true`, `policy_count=0` — 이번 조치 전후 변화 없음.
- **데이터 변경 없음**: 실행한 SQL 자체가 `pg_catalog` 조회(가드)와 `REVOKE`뿐이며 DML이 전혀 없어 구조적으로 데이터가 바뀔 수 없다.

## 6. 비파괴 HTTP 회귀 검증 (실측)

로컬 서버(admin :3000, 크루 앱 :3001)를 재기동해 확인 후 즉시 종료했다.

| 항목 | 결과 |
|---|---|
| 일반 사용자 weekly-cards | `HTTP 200` |
| mode=test | `HTTP 200`, 일반과 297개 키 완전 일치(차집합 0), 응답 바이트 단위 동일 |
| actAsTestUserId | `HTTP 200`, 위와 동일 |
| demoUserId(`/api/profile`) | `HTTP 200` |
| 공개 이력서(비로그인, snapshot 조회 경로) | `HTTP 200` |
| weekly-league(encre/oranke/phalanx) | 전부 `HTTP 200` |
| `week_confirmations` GET(`/api/cluster4/week-confirmations`) | 비로그인 `HTTP 401` — 이 라우트 자체가 문서화된 정책상 "비로그인=401"이 정상 동작(주석에 명시된 요구사항 표). service_role(`createAdminClient()`) 사용은 코드로 확인했고, 실제 로그인 세션으로 재현하는 파괴적 테스트는 지침에 따라 하지 않음 |
| 관련 `app`/`lib`/`components` 코드 diff | 이번 세션에서 변경 0건(세션 시작 시점부터 있던 무관한 변경 4건만 존재) |

## 7. 검증하지 않은 것 (한계, 명시적으로 기록)

- Google 로그인, 주차 확정처럼 실제 상태를 변경하는 동작은 지침에 따라 실행하지 않았다 — 관련 서버 코드가
  service_role을 쓰는지(정적 확인)와 비파괴 GET 응답만 확인했다.
- authenticated 역할의 실제 로그인 세션 기반 HTTP 재현은 하지 않았다 — grants 재조회로 대체.
- `pg_default_acl`·테이블 owner 조사는 하지 않았다(이번 조치 범위 밖, 별도 backlog #6에서 진행 예정) —
  따라서 "default privileges가 원인"이라는 서술은 이 문서에서도 가설로만 남긴다.

## 8. 남은 상태

- 이 건은 **완료**. `docs/security/2026-08-13-rls-backlog.md`의 4번 항목도 완료로 갱신했다.
- 나머지 backlog(1, 2, 3, 5, 6번)는 계속 미완료. 특히 6번(default privileges 조사)은 이번 문서의
  가설을 검증/반증할 다음 단계로 남아 있다.
