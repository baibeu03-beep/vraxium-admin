# RLS 후속 작업 백로그 (2026-08-13 사고 대응에서 분리)

각 항목은 개별 승인 후 진행한다. 이 문서 자체는 원칙적으로 상태 추적용이며, 실제 조치는 각 항목이
가리키는 별도 migration/문서에서 이뤄진다. **0번·0-1번·4번은 2026-08-14에 적용 완료됐고, 나머지는 전부 미적용 상태.**

## 0. set_crew_organization — 발견 및 조치 완료 (2026-08-14)
- **발견 경위**: 2026-08-13 사고 대응 이후 진행한 Security Advisor Warnings/Info 전수조사 중 별도로 발견된 P0.
  `public.set_crew_organization(bigint, text)`가 SECURITY DEFINER 함수인데 PUBLIC/anon/authenticated 에
  EXECUTE 가 열려 있어, 로그인 없이 REST RPC로 `user_profiles.organization_slug` 를 임의로 바꿀 수 있었음.
- **원인**: 원본 마이그레이션(2026-05-05_organization_aware_crew.sql)의 `REVOKE ... FROM PUBLIC`은 시그니처가
  `(text, text)`였던 옛 함수 대상이었는데, 이후 함수가 `(bigint, text)` + SECURITY DEFINER 로 재작성되면서
  원래의 REVOKE 가 지금 함수에는 적용된 적이 없었음(코드-실DB 드리프트). 두 저장소 모두 실사용 0건.
- **조치**: `db/migrations/2026-08-14_set_crew_organization_execute_lockdown.sql` — 이 함수 하나의 EXECUTE 만
  PUBLIC/anon/authenticated 에서 회수하고 service_role 유지. 함수 본문·데이터·다른 객체는 불변.
- **검증**: 적용 후 anon REST RPC 실제 호출 시 `HTTP 401` / `42501 permission denied` 확인, grants 재조회로
  PUBLIC/anon/authenticated EXECUTE 완전 소멸 확인. 상세: `docs/security/2026-08-14-set-crew-organization-emergency.md`.
- **상태**: ✅ 완료. 후속 작업 없음(단, admin_crew_list_view/set_crew_organization 자체를 DROP 하는 cleanup
  migration을 나중에 만들 경우 이 실제 시그니처 `(bigint, text)`를 기준으로 할 것 — `db/migrations/README.md` 참고).

## 0-1. apply_week_open_confirm — EXECUTE 드리프트 (2026-08-14 조치 완료)
- **발견 경위**: 위와 같은 Advisor 전수조사 중 발견. `public.apply_week_open_confirm(...)`은 원본 마이그레이션
  (2026-07-21_cluster4_week_opening_config_versions.sql)에서 `REVOKE ALL ... FROM PUBLIC; GRANT ... TO
  service_role;`로 명시적으로 service_role 전용이었는데, 실DB에는 anon/authenticated EXECUTE가 있음(드리프트).
- **실사용처(2026-08-14 재확인)**: `lib/adminTeamPartsInfoWeekDetailData.ts:542`의 `supabaseAdmin.rpc(...)`
  한 곳뿐(service_role 경유, 주차 개설 확정 API). 크루 앱 호출 0건.
- **현재 위험도**: set_crew_organization과 달리 이 함수는 SECURITY **INVOKER**(DEFINER 아님) — 호출자 권한을
  그대로 쓰므로, 2026-08-13 Stage1(anon/authenticated 쓰기 권한 회수)·Stage2(관련 테이블 RLS)가 이미 적용된
  지금은 호출해도 첫 테이블 접근(`cluster4_week_opening_config_versions` SELECT)에서 anon/authenticated
  권한이 0이라 즉시 permission denied로 실패할 것으로 추정(실제 실행 테스트는 안 함).
- **같은 조사에서 함께 발견된 사실(조치 대상 아님, 기록만)**: 같은 원본 마이그레이션의 19-20행·50행은
  `cluster4_week_opening_config_versions`에 `GRANT SELECT ... TO anon, authenticated`를 의도적으로 넣었고,
  *"RLS를 켜면 service_role(supabaseAdmin) 쓰기가 막힌다"*는 주석이 있었다 — 이건 **2026-08-13 사고 대응
  보고서(`docs/security/2026-08-13-rls-incident-report.md` 1절)가 이미 "기술적으로 틀린 전제"로 지목한 것과
  같은 종류의 오해다(service_role은 RLS를 항상 우회하므로 실제로는 안 막힘). 8/13 Stage2가 이 테이블을
  포함한 119개 테이블에 RLS를 켜고 이 SELECT도 회수했는데, 두 저장소 코드를 전수 확인한 결과 이 두 테이블을
  anon/authenticated로 직접 읽는 곳은 없어(전부 `supabaseAdmin`/`createAdminClient()` 경유) **실제 기능
  회귀는 없음**을 확인. `cluster4_week_opening_config_versions`/`cluster4_week_opening_configs` 두 테이블은
  **현재 상태(RLS on, anon/authenticated 권한 0) 그대로 유지**하기로 함 — 별도 승인 없이는 SELECT를
  다시 열지 않는다.
- **조치**: `db/migrations/2026-08-14_apply_week_open_confirm_execute_lockdown.sql` —
  `REVOKE EXECUTE ON FUNCTION public.apply_week_open_confirm(...) FROM PUBLIC, anon, authenticated;` +
  `GRANT ... TO service_role;`, 시그니처/SECURITY DEFINER/owner 사전확인 가드 포함. 2026-08-14 운영 DB 적용 완료.
- **검증**: 적용 후 grants 재조회로 PUBLIC/anon/authenticated EXECUTE 완전 소멸 + service_role/postgres 유지
  확인, anon REST RPC 실제 호출 시 `HTTP 401`/`42501 permission denied` 확인(함수 진입 전 차단). 관리자 주차
  개설 확정 API는 실제 데이터 변경 위험이 있어 POST 호출·service_role 직접 실행 없이 카탈로그/
  `has_function_privilege` 로만 service_role 권한 유지를 확인. 일반/mode=test/actAsTestUserId weekly-cards
  DTO 297개 키 완전 동일(바이트 단위), demoUserId·공개 이력서·weekly-league 전부 `HTTP 200`. 상세:
  `docs/security/2026-08-14-apply-week-open-confirm-emergency.md`.
- **상태**: ✅ 완료. `cluster4_week_opening_config_versions`/`cluster4_week_opening_configs` 두 테이블은
  이번 조치에서 손대지 않고 8/13 Stage2 상태(RLS on, anon/authenticated 권한 0) 그대로 유지.

## 1. admin_crew_list_view 과거 불일치
- 현재 상태: 카탈로그(anon/authenticated 권한 없음) + 실HTTP(`401`) 둘 다 안전 확인됨.
- 이슈: 조사 중 한 차례 anon key로 `200`+41행(개인정보 포함)이 관측됐으나 재현되지 않았고, 원인 미상.
- 다음 행동(제안, 미확정): Supabase 대시보드에 변경 이력/로그가 있다면 그 시점 전후 확인. 원인 특정 안 되면 정기 재확인(예: 다음 Security Advisor 재실행 시 같이 점검)만으로 종결 검토.

## 2. get_week_status_counts RPC
- 확인된 사실: `LANGUAGE sql STABLE`(SECURITY INVOKER, DEFINER 아님), owner=`postgres`, 두 저장소 모두 실사용 0건, `anon, authenticated`에 EXECUTE 부여된 상태.
- 참고: Stage 2로 `user_week_statuses`의 anon/authenticated SELECT가 이미 회수돼, 이 RPC를 지금 호출해도 내부적으로 빈 결과만 반환됨(SECURITY INVOKER라 호출자 권한을 따름) — 실질 위험은 이미 낮아짐.
- 제안(미확정): `REVOKE EXECUTE ON FUNCTION public.get_week_status_counts(uuid) FROM anon, authenticated;` 한 줄. 별도 승인 필요.

## 3. SECURITY INVOKER 전환 검토
- 대상: `crew_list_view`(현재 anon/authenticated 권한 자체가 없으므로 시급성 낮음), 그 외 Security Advisor가 `security_definer_view`로 잡는 뷰 전반.
- 분석 요지: service_role은 BYPASSRLS라 invoker/definer 설정과 무관하게 항상 전체 접근 가능 — 전환해도 기존 service_role 경로는 안 깨짐. 다만 뷰마다 실제 안전한지는 개별 확인 필요(이번엔 crew_list_view만 조사, 나머지 뷰 전수조사 안 함).
- 다음 행동(제안): Security Advisor의 `security_definer_view` 경고 목록 전수 확보 후 뷰별 개별 판단.

## 4. SELECT GRANT만 남고 정책 없는 5개 테이블 (2026-08-14 조치 완료)
- 대상: `auth_accounts`, `cluster4_line_point_configs`, `cluster4_roster_card_stats`, `process_point_awards`, `week_confirmations`
- **조사(2026-08-14)**: 두 저장소 코드 전수 확인 — 5개 전부 소비처가 `supabaseAdmin`/`createAdminClient()`
  (service_role)뿐이고 브라우저 직접 접근 코드 0건. 추적된 migration 어디에도 이 5개 테이블에 대한 명시적
  `GRANT SELECT TO anon, authenticated`가 없음(전부 `CREATE TABLE`+`ENABLE RLS`만 존재,
  `week_confirmations`는 CREATE TABLE 자체가 이 저장소 migration 이력에 없음).
  **왜 이 권한이 부여돼 있었는지는 아직 확정되지 않았다** — "신규 테이블 생성 시 default privileges로
  자동 부여됐을 것"이라는 가설만 세워둔 상태이며, `pg_default_acl`과 테이블 생성 owner를 별도로 확인하기
  전까지는 확정 원인으로 쓰지 않는다(계속 6번 항목에서 조사).
- **조치**: `db/migrations/2026-08-14_stray_select_grant_5tables_revoke.sql` — 5개 테이블 각각 PUBLIC/
  anon/authenticated의 SELECT만 회수, RLS·정책·데이터·service_role/postgres 권한은 전혀 변경하지 않음.
  테이블별 RLS 활성화·정책 0개·service_role 권한 보유 사전확인 가드 포함, 단일 트랜잭션, idempotent.
  2026-08-14 운영 DB 적용 완료.
- **검증**: 적용 전 anon REST 실측 `200`+빈 배열(RLS가 이미 전량 차단, 데이터 노출 없었음) → 적용 후
  5개 전부 `HTTP 401`/`42501 permission denied`로 전환 확인. grants 재조회로 anon/authenticated SELECT
  완전 소멸 + service_role/postgres·RLS·정책 개수 불변 확인. 일반/mode=test/actAsTestUserId weekly-cards
  DTO 297개 키 완전 동일(바이트 단위) 재검증, demoUserId·공개 이력서·weekly-league 전부 `HTTP 200`,
  관련 `app`/`lib`/`components` 코드 diff 0건. 상세: `docs/security/2026-08-14-stray-select-grant-5tables.md`.
- **상태**: ✅ 완료.

## 5. UWP 포인트복구 임시/백업 테이블 9개
- 대상: `uwp_point_recovery_backup_20260726`(+6개 변형), `uwp_recovery_chunk_manifest_20260726`, `uwp_recovery_staging_20260726`
- 현재 상태: Stage 2로 anon/authenticated 접근 차단 완료(락다운 119개에 포함). 프로덕션 코드 참조 0건 확정.
- 미결정 사항: 2026-07-26 포인트 원장 복구의 감사 증적이므로 보존 기간 필요 — 삭제 시점은 이번 조사 범위 밖, **별도 결정 필요**.

## 6. 기본권한(default privileges) 및 신규 테이블 재발방지

**완료된 부분**: `db/migrations/README.md`의 "별도 RLS 정책은 두지 않는다"는 옛 원칙을 이번 작업(2026-08-13)에서 교체 완료 — 이제 "기본 RLS 활성화 + 브라우저 접근 테이블만 최소 정책 + service_role 전용은 정책 없음 + 신규 테이블마다 검토 필수" 4원칙으로 명시돼 있다.

**아직 미완료(그대로 남겨둠)** — 아래는 전부 미적용/미결정:
- 준비된 산출물(전부 미적용/미커밋, 이전 대화의 `rls-prevention-plan.md` 아티팩트 참고):
  - `pg_default_acl` 조사 쿼리 + owner별 `ALTER DEFAULT PRIVILEGES` 템플릿(owner 추측 안 함, 조사 후 채워야 함)
  - 신규 테이블 마이그레이션 템플릿(RLS 활성화 필수 체크리스트)
  - CI 정적 검사 스크립트 초안(`verify-migrations-rls-safety.mjs`) — PR에서 변경된 마이그레이션 파일만 검사, DB 접속 불필요
  - CI 실DB 감사 스크립트 초안(`verify-rls-live-audit.mjs`) — **신규 GitHub Secret 필요, 별도 결정 필요**(이 저장소의 "자동 실행 도구를 두지 않는다" 원칙의 예외가 됨)
  - `CLAUDE.md`/`db/migrations/README.md` 원칙 문구 제안
- **범위 확장(2026-08-14 추가, 미적용)**: Advisor Warnings 전수조사에서 `function_search_path_mutable` 46개 중
  대다수가 "명시적 REVOKE를 한 적이 없어 Postgres 기본값(신규 함수 생성 시 PUBLIC에 자동 EXECUTE 부여)이 그대로
  살아있는" 케이스로 확인됨. 지금까지의 재발방지 항목은 **테이블**의 default privileges만 다뤘는데,
  **함수의 default EXECUTE 권한도 같은 재발방지 점검·템플릿 범위에 포함**시켜야 한다는 근거가 이번에 추가됨
  (set_crew_organization/apply_week_open_confirm 드리프트 두 건 모두 "명시적으로 잠갔던 게 이후 재작성되며
  풀린" 패턴이라, 신규/재작성 함수마다 EXECUTE 권한을 명시적으로 재검토하는 절차가 필요해 보임). 아직 조사만
  됐고 템플릿·CI 스크립트 반영은 안 함.
- 결정 필요 3가지: (1) 실DB 야간 CI를 둘지 (2) 둔다면 service_role 대신 읽기 전용 별도 role을 새로 만들지 (3) 허용목록 관리 방식.
