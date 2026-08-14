# set_crew_organization 긴급 대응 — 별도 후속 기록

- **발견 경위**: 2026-08-13 RLS 사고 대응(`docs/security/2026-08-13-rls-incident-report.md`)을 마친 뒤,
  Supabase Security Advisor의 **Warnings/Info 전체 항목**(194행)을 실DB 기준으로 전수조사하는 과정에서
  8/13 사고와는 **완전히 별개로** 발견된 P0. 8/13 작업으로는 커버되지 않는 종류의 노출이었다.
- **재현 가능한 SQL**: `db/migrations/2026-08-14_set_crew_organization_execute_lockdown.sql`
- **적용 일시(운영 DB)**: 2026-08-14, 이 마이그레이션 파일과 동일한 SQL을 Node 스크립트(`pg` 드라이버, 사용자가
  `.env.local`의 `SUPABASE_DB_URL`에 직접 입력한 세션 pooler 자격정보 사용)로 직접 실행해 적용.

## 1. 무엇이 문제였는가

`public.set_crew_organization(p_legacy_user_id bigint, p_organization_slug text)`가 **SECURITY DEFINER**
함수인데 `PUBLIC`/`anon`/`authenticated` 전부에 `EXECUTE` 권한이 있었다. 함수 본문은:

```sql
-- 조회: public.users.legacy_user_id → id
-- 검증: p_organization_slug ∈ {encre, oranke, phalanx} 아니면 예외
-- 쓰기: UPDATE public.user_profiles SET organization_slug = ..., updated_at = now() WHERE user_id = v_user_id
```

SECURITY DEFINER라 **함수 소유자(postgres) 권한으로 실행**된다 — 즉 2026-08-13에 anon/authenticated의
테이블 권한을 아무리 회수해도, 이 함수를 통해서는 그 회수와 무관하게 `user_profiles.organization_slug`를
실제로 변경할 수 있는 경로였다. 로그인 없이 `legacy_user_id` 하나와 조직 slug(3개 중 하나)만 맞히면
성공하는 구조라 공격 조건도 낮았다.

## 2. 왜 발생했는가

- 원본(`db/migrations/2026-05-05_organization_aware_crew.sql:90-110`)의 함수는 시그니처가 `(text, text)`였고,
  "SECURITY DEFINER 사용하지 않음 → service_role 권한이 그대로 적용된다"는 주석과 함께
  `REVOKE EXECUTE ... FROM PUBLIC; GRANT ... TO service_role;`로 명시적으로 잠가뒀었다.
- 그런데 실DB의 현재 함수는 시그니처가 `(bigint, text)`로 바뀌었고 본문도 `users.legacy_user_id` 조회
  방식으로 완전히 재작성돼 있었다 — 원래의 REVOKE는 옛 시그니처 대상이라 **지금 함수에는 애초에 적용된 적이
  없다**(같은 이름의 함수가 다른 시그니처로 재작성되며 발생하는 전형적인 드리프트).
- `db/migrations/README.md`에는 이미 이 함수가 "2026-05-11 이후 admin app 사용 안 함(Deprecated)"으로
  기록돼 있었고, 두 저장소(`vraxium-admin`, `vraxium`) 전체에서 실제 호출 코드는 0건으로 재확인됐다.

## 3. 조사·적용 범위

| 항목 | 내용 |
|---|---|
| 대상 | `public.set_crew_organization(bigint, text)` 이 함수 하나만 |
| 조치 | `REVOKE EXECUTE ... FROM PUBLIC, anon, authenticated;` + `GRANT EXECUTE ... TO service_role;` |
| 건드리지 않은 것 | 함수 본문, search_path, 다른 함수·테이블·정책, 모든 데이터, 8/13 마이그레이션 파일 |
| 안전장치 | 적용 직전 "시그니처 1개만 존재 / SECURITY DEFINER=true / owner=postgres"를 재확인하고, 예상과 다르면 트랜잭션 전체를 중단하는 가드 포함 |

## 4. 적용 전 사전확인 결과 (실측)

- 오버로드: `set_crew_organization`라는 이름의 함수는 정확히 1개(oid=25643)만 존재.
- `pg_get_functiondef` 실제 정의 확인 — 위 1절의 본문과 일치, 동적 SQL·타 함수 호출 없음.
- owner=`postgres`, `security_definer`=`true`, `search_path` 미고정(`proconfig=null`, 이번에 변경 안 함).
- 적용 전 grants: `PUBLIC`/`anon`/`authenticated`/`postgres`/`service_role` 전부 EXECUTE 보유.
- 원본 REVOKE/GRANT 원문(2026-05-05 마이그레이션, 시그니처 `(text, text)`) 확보 — 2절 참고.

## 5. 운영 DB 적용 결과 (실측)

- 마이그레이션 트랜잭션 COMMIT 성공(가드 통과).
- **적용 후 grants 재조회 결과: `postgres`, `service_role` 두 role만 EXECUTE 보유.**
  **PUBLIC/anon/authenticated의 EXECUTE는 전부 사라짐.**
- **anon REST RPC 실제 호출 테스트**: `POST {SUPABASE_URL}/rest/v1/rpc/set_crew_organization`을
  anon key로, 실존하지 않는 sentinel 값(`p_legacy_user_id=-999999999`)으로 호출 →
  **`HTTP 401`**, 응답 본문 **`{"code":"42501","message":"permission denied for function set_crew_organization"}`**.
  PostgREST가 함수 진입 이전(권한 체크 단계)에서 차단한다는 뜻으로, 함수 본문(UPDATE 로직)은 전혀 실행되지
  않았다.
- **데이터 변경 없음**: 실행한 SQL 자체가 `pg_catalog` 조회(가드)와 `REVOKE`/`GRANT`뿐이며 `UPDATE`/`INSERT`/
  `DELETE` 문이 전혀 포함되지 않아, 구조적으로 어떤 테이블의 데이터도 바뀔 수 없다(별도 스냅샷 대조로 확인한
  것이 아니라 실행된 SQL 자체에 DML이 없다는 사실로 보장됨).

## 6. 검증하지 않은 것 (한계, 명시적으로 기록)

- **authenticated 역할의 실제 로그인 세션 기반 HTTP 재현은 하지 않았다.** 로그인 자격정보를 다루지 않는다는
  원칙에 따라, `information_schema.routine_privileges` 재조회로 `authenticated` grantee 행이 사라졌음을
  확인하는 것으로 대체했다 — anon과 동일한 PostgREST 권한 체크 경로를 타므로 결과가 다를 이유는 없지만,
  브라우저에서 실제 로그인한 계정으로 직접 호출해 401을 재현한 것은 아니다.
- 서비스 롤(`supabaseAdmin`)로 이 함수를 실제 호출해보는 테스트는 하지 않았다(어차피 미사용 함수라 호출하면
  실데이터가 변경되므로, 지침에 따라 쓰기 RPC 실행 자체를 하지 않음). service_role의 EXECUTE 권한이 grants
  조회상 유지돼 있다는 사실로 대체.

## 7. 남은 상태

- 이 건은 **완료**. 후속 조치 없음(단, `set_crew_organization`/`admin_crew_list_view`를 나중에 DROP하는
  cleanup 마이그레이션을 만들 경우 실제 시그니처 `(bigint, text)`를 기준으로 할 것).
- 같은 조사에서 함께 발견된 `apply_week_open_confirm`(EXECUTE 드리프트, SECURITY INVOKER라 현재 위험도는
  낮음으로 추정)과 나머지 Warnings/Info 항목은 별도 트랙으로 미완료 상태 유지 —
  `docs/security/2026-08-13-rls-backlog.md`의 0-1번 및 1~6번 참고.
