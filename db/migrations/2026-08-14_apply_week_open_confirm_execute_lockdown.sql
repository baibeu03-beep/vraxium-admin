-- 2026-08-14_apply_week_open_confirm_execute_lockdown.sql
--
-- 목적: public.apply_week_open_confirm(...)의 EXECUTE 권한을 원본 설계
--       (2026-07-21_cluster4_week_opening_config_versions.sql)대로 service_role 전용으로 복구.
--       Security Advisor Warnings/Info 전수조사 중 set_crew_organization과 함께 발견된 EXECUTE 드리프트.
--       (경위·검증: docs/security/2026-08-14-apply-week-open-confirm-emergency.md)
--
-- 배경:
--   - 원본(2026-07-21_cluster4_week_opening_config_versions.sql:106-112) 주석: "함수 실행은 서비스롤
--     (supabaseAdmin) 전용 — 공개(anon/authenticated) 실행 차단". REVOKE ALL ... FROM PUBLIC; GRANT
--     EXECUTE ... TO service_role; 로 명시적으로 잠갔었으나, 실DB에는 anon/authenticated에도 EXECUTE가
--     있는 상태로 확인됨(드리프트, set_crew_organization과 같은 패턴).
--   - 실사용처는 vraxium-admin `lib/adminTeamPartsInfoWeekDetailData.ts:542`의
--     `supabaseAdmin.rpc("apply_week_open_confirm", ...)` 한 곳뿐(service_role 경유, 주차 개설 확정 API).
--     크루 앱(vraxium)에는 호출 코드 0건.
--   - 이 함수는 SECURITY **INVOKER**(DEFINER 아님) — 호출자 권한을 그대로 쓰므로, 2026-08-13 Stage1
--     (anon/authenticated 쓰기 권한 회수)·Stage2(cluster4_week_opening_config_versions/configs RLS 활성화)가
--     이미 적용된 지금은 anon/authenticated가 호출해도 함수 본문 첫 SELECT에서 permission denied로
--     실패하는 상태였다 — 실질 위험은 이미 낮았으나 EXECUTE 권한 자체는 원래 설계로 복구.
--
-- 범위(정확히 이것만 함):
--   - public.apply_week_open_confirm(uuid, text, jsonb, uuid, timestamptz, boolean, integer, integer,
--     integer, integer) 이 함수 하나의 EXECUTE 권한만 변경
--   - 함수 DROP/재생성 없음, 함수 본문·시그니처·search_path 변경 없음
--   - cluster4_week_opening_config_versions / cluster4_week_opening_configs 두 테이블은 이 마이그레이션에서
--     전혀 손대지 않음(RLS·권한·데이터 현재 상태 그대로 유지 — 8/13 Stage2 상태 그대로)
--   - 다른 함수·테이블·정책 변경 없음
--
-- 안전장치: 적용 직전 실제 상태(이 시그니처의 함수가 정확히 1개 존재 / SECURITY DEFINER=false /
--           owner=postgres)를 재확인하고, 예상과 다르면 예외를 던져 트랜잭션 전체를 중단한다.
-- 재실행: REVOKE/GRANT는 이미 그 상태여도 에러 없이 끝나므로 이 파일은 몇 번 다시 실행해도 안전하다(멱등).
--
-- 운영 DB 적용 이력: 2026-08-14, 이 파일과 동일한 SQL을 스크립트로 직접 실행해 적용 완료.
--                    적용 후 grants 재조회 결과 postgres/service_role 두 role만 EXECUTE 보유,
--                    anon REST RPC 호출 시 HTTP 401 / PostgREST 42501(permission denied)로
--                    함수 진입 자체가 차단됨을 실측 확인함.
--
-- 8/13 마이그레이션, 8/14 set_crew_organization 마이그레이션 모두와 완전히 별개이며 수정하지 않는다.

BEGIN;

DO $guard$
DECLARE
  v_match_count integer;
  v_secdef      boolean;
  v_owner       text;
BEGIN
  SELECT count(*) INTO v_match_count
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'apply_week_open_confirm'
    AND pg_get_function_identity_arguments(p.oid) =
      'p_week_id uuid, p_org text, p_config jsonb, p_actor uuid, p_effective_from timestamp with time zone, p_write_recognition boolean, p_min_points_a integer, p_exec_points_b integer, p_recognition_count_n integer, p_recognition_calc_version integer';

  IF v_match_count <> 1 THEN
    RAISE EXCEPTION
      'ABORT: public.apply_week_open_confirm(...) 10-인자 시그니처의 함수가 정확히 1개가 아님(실제 %개) — 마이그레이션 중단',
      v_match_count;
  END IF;

  SELECT p.prosecdef, r.rolname
    INTO v_secdef, v_owner
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  JOIN pg_roles r ON r.oid = p.proowner
  WHERE n.nspname = 'public'
    AND p.proname = 'apply_week_open_confirm'
    AND pg_get_function_identity_arguments(p.oid) =
      'p_week_id uuid, p_org text, p_config jsonb, p_actor uuid, p_effective_from timestamp with time zone, p_write_recognition boolean, p_min_points_a integer, p_exec_points_b integer, p_recognition_count_n integer, p_recognition_calc_version integer';

  IF v_secdef IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'ABORT: SECURITY DEFINER 상태가 예상(false)과 다름(실제 %) — 마이그레이션 중단', v_secdef;
  END IF;

  IF v_owner IS DISTINCT FROM 'postgres' THEN
    RAISE EXCEPTION 'ABORT: owner가 예상(postgres)과 다름(실제 %) — 마이그레이션 중단', v_owner;
  END IF;
END
$guard$;

-- 핵심 조치: PUBLIC/anon/authenticated의 EXECUTE 회수, service_role만 명시적으로 유지(원본 설계 그대로)
REVOKE EXECUTE ON FUNCTION public.apply_week_open_confirm(
  uuid, text, jsonb, uuid, timestamptz, boolean, integer, integer, integer, integer
) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.apply_week_open_confirm(
  uuid, text, jsonb, uuid, timestamptz, boolean, integer, integer, integer, integer
) TO service_role;

COMMIT;

-- ─────────────────────────────────────────────────────────────────────────
-- ROLLBACK (참고용 — 이 트랜잭션에는 포함되지 않으며 실행되지 않는다. 이번 조치가
-- 실제로 다른 기능을 깨뜨렸다고 확인된 경우에만 아래 주석을 해제해 별도로 실행할 것.
-- 실행 시 PUBLIC/anon/authenticated EXECUTE가 다시 열려 이번에 발견한 드리프트가 재발한다.)
--
-- BEGIN;
-- GRANT EXECUTE ON FUNCTION public.apply_week_open_confirm(
--   uuid, text, jsonb, uuid, timestamptz, boolean, integer, integer, integer, integer
-- ) TO PUBLIC, anon, authenticated;
-- COMMIT;
-- ─────────────────────────────────────────────────────────────────────────
