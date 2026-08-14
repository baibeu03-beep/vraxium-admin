# apply_week_open_confirm EXECUTE 드리프트 원상복구 — 후속 기록

- **발견 경위**: `set_crew_organization` P0 대응(`docs/security/2026-08-14-set-crew-organization-emergency.md`)과
  같은 Security Advisor Warnings/Info 전수조사 중 함께 발견. set_crew_organization과 달리 이 함수는
  SECURITY DEFINER가 아니라서 별도 P0 등급 경고로 잡히지는 않았지만, 원본 설계와 실DB가 어긋나는
  같은 종류의 드리프트라 이어서 조사·조치했다.
- **재현 가능한 SQL**: `db/migrations/2026-08-14_apply_week_open_confirm_execute_lockdown.sql`
- **적용 일시(운영 DB)**: 2026-08-14, 위 마이그레이션 파일과 동일한 SQL을 Node 스크립트(`pg` 드라이버)로 직접 실행.

## 1. 무엇이 문제였는가

`public.apply_week_open_confirm(...)`(10개 인자, 주차 오픈 확정을 버전 이력 append + 최신 config upsert로
원자 처리)은 원본 마이그레이션(`2026-07-21_cluster4_week_opening_config_versions.sql:106-112`)에서
"함수 실행은 서비스롤(supabaseAdmin) 전용 — 공개(anon/authenticated) 실행 차단" 주석과 함께
`REVOKE ALL ... FROM PUBLIC; GRANT EXECUTE ... TO service_role;`로 명시적으로 잠가뒀었다. 그런데 실DB에는
PUBLIC/anon/authenticated 모두에 EXECUTE가 열려 있는 상태였다.

이 함수는 SECURITY **INVOKER**(DEFINER 아님)라 set_crew_organization만큼 즉각적인 위험은 아니었다 — 호출자
권한을 그대로 쓰므로, 2026-08-13 Stage1(anon/authenticated 쓰기 권한 회수)·Stage2(`cluster4_week_opening_
config_versions`/`cluster4_week_opening_configs` RLS 활성화, 정책 0개)가 이미 적용된 상태에서는 anon/
authenticated가 이 함수를 호출해도 함수 본문 첫 문장(`SELECT ... FROM cluster4_week_opening_config_
versions`)에서 해당 테이블에 대한 권한이 전혀 없어 즉시 `permission denied for table`로 실패하는 상태였다.
그럼에도 "EXECUTE 권한 자체가 원래 설계와 다르게 열려 있다"는 사실 자체는 원상복구가 필요했다.

## 2. 왜 발생했는가 / 함께 발견한 사실

- 원본 마이그레이션의 REVOKE/GRANT가 어느 시점에 재작성되거나 재적용되며 풀린 것으로 보이며,
  set_crew_organization과 마찬가지로 "명시적으로 잠갔던 함수가 이후 어딘가에서 다시 열린" 패턴이다.
- **조사 중 함께 발견(이번 조치 대상은 아니고 기록만)**: 같은 원본 마이그레이션 19-20행·50행은
  `cluster4_week_opening_config_versions`에 `GRANT SELECT ... TO anon, authenticated`를 의도적으로 넣었고,
  *"RLS를 켜면 service_role(supabaseAdmin) 쓰기가 막힌다"*는 주석이 있었다. **이건 2026-08-13 RLS 사고
  대응 보고서(`docs/security/2026-08-13-rls-incident-report.md` 1절)가 이미 "기술적으로 틀린 전제"로 지목한
  것과 정확히 같은 종류의 오해다** — service_role은 RLS를 항상 우회하므로 실제로는 막히지 않는다.
  8/13 Stage2가 이 테이블을 포함한 119개 테이블에 RLS를 켜고 이 SELECT도 함께 회수했는데, 이는 그 옛
  오해 주석이 실질적으로 대체(supersede)된 결과다. 두 저장소 코드를 전수 확인한 결과 이 두 테이블을
  anon/authenticated로 직접 읽는 곳은 없어(전부 `supabaseAdmin`/`createAdminClient()` 경유) **실제 기능
  회귀는 없음**을 확인했다. `cluster4_week_opening_config_versions`/`cluster4_week_opening_configs` 두
  테이블은 이번 조치에서 전혀 건드리지 않았고, RLS·권한·데이터 모두 8/13 Stage2 상태 그대로 유지한다.

## 3. 조사·적용 범위

| 항목 | 내용 |
|---|---|
| 대상 | `public.apply_week_open_confirm(uuid, text, jsonb, uuid, timestamptz, boolean, integer, integer, integer, integer)` 이 함수 하나만 |
| 조치 | `REVOKE EXECUTE ... FROM PUBLIC, anon, authenticated;` + `GRANT EXECUTE ... TO service_role;` |
| 건드리지 않은 것 | 함수 본문, search_path, 두 테이블(RLS·권한·데이터), 다른 함수·정책, 8/13·8/14(set_crew_organization) 마이그레이션 파일 |
| 안전장치 | 적용 직전 "시그니처 1개만 존재 / SECURITY DEFINER=false / owner=postgres"를 재확인, 예상과 다르면 트랜잭션 전체 중단 |

## 4. 적용 전 사전확인 결과 (실측)

- 오버로드: 이 이름의 함수는 정확히 1개(oid=144225, 10-인자 시그니처)만 존재.
- `pg_get_functiondef` 정의 확인 — 동적 SQL·타 함수 호출 없음, `cluster4_week_opening_config_versions`(INSERT)와 `cluster4_week_opening_configs`(INSERT ... ON CONFLICT DO UPDATE)만 다룸.
- owner=`postgres`, `security_definer`=`false`(INVOKER), search_path 미고정(이번에 변경 안 함).
- 적용 전 grants: `anon`/`authenticated`/`postgres`/`service_role` 전부 EXECUTE 보유(`has_function_privilege`로도 anon=true/authenticated=true 확인).
- 원본 REVOKE/GRANT 원문(2026-07-21 마이그레이션) 확보 — 2절 참고.
- 실사용처: `lib/adminTeamPartsInfoWeekDetailData.ts:542`의 `supabaseAdmin.rpc(...)` 한 곳뿐(service_role 경유, 주차 개설 확정 API). 크루 앱 호출 0건.

## 5. 운영 DB 적용 결과 (실측)

- 마이그레이션 트랜잭션 COMMIT 성공(가드 통과).
- **적용 후 grants 재조회 결과: `postgres`, `service_role` 두 role만 EXECUTE 보유.** PUBLIC/anon/authenticated 없음.
- `has_function_privilege`: `anon_execute=false`, `authenticated_execute=false`, `service_role_execute=true`, `postgres_execute=true`.
- **anon REST RPC 실제 호출 테스트**: `POST {SUPABASE_URL}/rest/v1/rpc/apply_week_open_confirm`을 anon key로,
  `p_week_id`에 실존하지 않는 sentinel UUID(`00000000-0000-0000-0000-000000000000`)를 넣어 호출 →
  **`HTTP 401`**, 응답 본문 **`{"code":"42501","message":"permission denied for function apply_week_open_confirm"}`**.
  함수 진입 이전(권한 체크 단계)에서 차단됨을 확인 — 함수 본문(INSERT 로직)은 전혀 실행되지 않았고, sentinel
  값 자체도 실존 데이터와 무관해 이중으로 안전했다.
- **관리자 주차 개설 확정 API는 실제 호출하지 않음**: 실데이터를 변경할 수 있는 POST이므로, 지침에 따라
  service_role 권한은 위 카탈로그 조회·`has_function_privilege`로만 확인했다(실제 실행 X).
- **데이터 변경 없음**: 실행한 SQL 자체가 `pg_catalog` 조회(가드)와 `REVOKE`/`GRANT`뿐이며 DML이 전혀
  포함되지 않아, 구조적으로 어떤 테이블의 데이터도 바뀔 수 없다.

## 6. 비파괴 HTTP 회귀 검증 (실측)

로컬 서버(admin :3000, 크루 앱 :3001)를 재기동해 확인 후 즉시 종료했다.

| 항목 | 결과 |
|---|---|
| 일반 사용자 weekly-cards | `HTTP 200` |
| mode=test | `HTTP 200`, 일반과 297개 키 완전 일치(차집합 0), 응답 바이트 단위 동일 |
| actAsTestUserId | `HTTP 200`, 위와 동일 |
| demoUserId(`/api/profile`) | `HTTP 200` |
| 공개 이력서(비로그인) | `HTTP 200` |
| weekly-league(encre/oranke/phalanx) | 전부 `HTTP 200` |
| 관련 `app`/`lib`/`components` 코드 diff | 이번 세션에서 변경 0건(`git status` 확인 — 세션 시작 시점부터 있던 무관한 변경 4건만 존재, 이번 작업과 무관) |

## 7. 검증하지 않은 것 (한계, 명시적으로 기록)

- 관리자 주차 개설 확정 API에 대한 실제 POST 호출은 하지 않았다(실데이터 변경 위험) — service_role의
  실행 가능 여부는 권한 카탈로그·`has_function_privilege`로만 확인했고, 실제 함수 실행 자체는 검증하지 않았다.
- authenticated 역할의 실제 로그인 세션 기반 HTTP 재현은 하지 않았다(set_crew_organization 때와 동일 원칙) —
  grants 재조회로 `authenticated` grantee 행이 없음을 확인하는 것으로 대체했다.
- snapshot **생성** 호출은 하지 않았다. weekly-cards 조회 응답이 곧 snapshot 조회 경로 확인이다.

## 8. 남은 상태

- 이 건은 **완료**. `cluster4_week_opening_config_versions`/`cluster4_week_opening_configs` 두 테이블은
  현재 상태(8/13 Stage2와 동일: RLS on, anon/authenticated 권한 0) 그대로 유지하며, 이번 조치로도 앞으로도
  별도 승인 없이는 바꾸지 않는다.
- `docs/security/2026-08-13-rls-backlog.md`의 0-1번 항목도 완료로 갱신했다. 나머지 backlog(1~6번)는 계속 미완료.
