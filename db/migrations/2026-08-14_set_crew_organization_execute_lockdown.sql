-- 2026-08-14_set_crew_organization_execute_lockdown.sql
--
-- 목적: public.set_crew_organization(bigint, text) — SECURITY DEFINER 함수인데
--       PUBLIC/anon/authenticated에 EXECUTE가 열려 있어 로그인 없이 REST RPC로
--       user_profiles.organization_slug를 직접 변경할 수 있었던 상태를 긴급 차단.
--       (2026-08-13 RLS 사고 대응과는 별개로, Security Advisor Warnings/Info 전수조사
--        중 새로 발견된 P0. 상세 경위: docs/security/2026-08-14-set-crew-organization-emergency.md)
--
-- 배경:
--   - 원본 마이그레이션(2026-05-05_organization_aware_crew.sql)의 함수 시그니처는
--     (text, text)였고 SECURITY DEFINER를 쓰지 않는다고 명시했으며,
--     REVOKE EXECUTE ... FROM PUBLIC; GRANT ... TO service_role; 로 잠가뒀었다.
--   - 그러나 실DB의 현재 함수는 시그니처가 (bigint, text)로 바뀌었고 SECURITY DEFINER다
--     — 본문도 users.legacy_user_id 조회 방식으로 재작성되어 있어, 원본 마이그레이션
--     REVOKE(다른 시그니처 대상)가 지금 함수에는 애초에 적용된 적이 없었다.
--     README에도 이 함수는 2026-05-11 이후 admin 앱 미사용(Deprecated)으로 이미 기록돼 있었다.
--   - 두 저장소(vraxium-admin, vraxium) 전체에서 이 함수를 호출하는 코드는 0건으로 확인됨.
--
-- 범위(정확히 이것만 함):
--   - public.set_crew_organization(bigint, text) 이 함수 하나의 EXECUTE 권한만 변경
--   - 함수 DROP/재생성 없음, 함수 본문·search_path 변경 없음
--   - 다른 함수·테이블·정책·데이터 변경 없음
--   - 시그니처를 정확히 지정하므로 다른 오버로드가 있어도 영향 없음(실측: 이 시그니처 외
--     오버로드는 존재하지 않음을 사전 확인함)
--
-- 안전장치: 적용 직전 실제 상태(이 시그니처의 함수가 정확히 1개 존재 / SECURITY DEFINER=true /
--           owner=postgres)를 재확인하고, 예상과 다르면 예외를 던져 트랜잭션 전체를 중단한다.
-- 재실행: REVOKE/GRANT는 이미 그 상태여도 에러 없이 끝나므로 이 파일은 몇 번 다시 실행해도 안전하다(멱등).
--
-- 운영 DB 적용 이력: 2026-08-14, 이 파일과 동일한 SQL을 스크립트로 직접 실행해 적용 완료.
--                    적용 후 grants 재조회 결과 postgres/service_role 두 role만 EXECUTE 보유,
--                    anon REST RPC 호출 시 HTTP 401 / PostgREST 42501(permission denied)로
--                    함수 진입 자체가 차단됨을 실측 확인함.
--
-- 8/13 마이그레이션(2026-08-13_rls_security_incident_remediation.sql)은 이 파일과
-- 완전히 별개이며 수정하지 않는다.

BEGIN;

DO $guard$
DECLARE
  v_match_count integer;
  v_secdef      boolean;
  v_owner       text;
BEGIN
  -- 이 시그니처의 함수가 정확히 1개만 있는지 확인(오버로드 혼선 방지)
  SELECT count(*) INTO v_match_count
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'set_crew_organization'
    AND pg_get_function_identity_arguments(p.oid) = 'p_legacy_user_id bigint, p_organization_slug text';

  IF v_match_count <> 1 THEN
    RAISE EXCEPTION
      'ABORT: public.set_crew_organization(bigint, text) 시그니처의 함수가 정확히 1개가 아님(실제 %개) — 마이그레이션 중단',
      v_match_count;
  END IF;

  SELECT p.prosecdef, r.rolname
    INTO v_secdef, v_owner
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  JOIN pg_roles r ON r.oid = p.proowner
  WHERE n.nspname = 'public'
    AND p.proname = 'set_crew_organization'
    AND pg_get_function_identity_arguments(p.oid) = 'p_legacy_user_id bigint, p_organization_slug text';

  IF v_secdef IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'ABORT: SECURITY DEFINER 상태가 예상(true)과 다름(실제 %) — 마이그레이션 중단', v_secdef;
  END IF;

  IF v_owner IS DISTINCT FROM 'postgres' THEN
    RAISE EXCEPTION 'ABORT: owner가 예상(postgres)과 다름(실제 %) — 마이그레이션 중단', v_owner;
  END IF;
END
$guard$;

-- 핵심 조치: PUBLIC/anon/authenticated의 EXECUTE 회수, service_role만 명시적으로 유지
REVOKE EXECUTE ON FUNCTION public.set_crew_organization(bigint, text) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.set_crew_organization(bigint, text) TO service_role;

COMMIT;

-- ─────────────────────────────────────────────────────────────────────────
-- ROLLBACK (참고용 — 이 트랜잭션에는 포함되지 않으며 실행되지 않는다. 이번 조치가
-- 실제로 다른 기능을 깨뜨렸다고 확인된 경우에만 아래 주석을 해제해 별도로 실행할 것.
-- 실행 시 PUBLIC/anon/authenticated EXECUTE가 다시 열려 이번에 P0로 판단한 노출이 재발한다.)
--
-- BEGIN;
-- GRANT EXECUTE ON FUNCTION public.set_crew_organization(bigint, text) TO PUBLIC, anon, authenticated;
-- COMMIT;
-- ─────────────────────────────────────────────────────────────────────────
