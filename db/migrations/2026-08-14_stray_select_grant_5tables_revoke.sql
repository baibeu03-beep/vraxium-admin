-- 2026-08-14_stray_select_grant_5tables_revoke.sql
--
-- 목적: RLS는 켜져 있고 정책은 0개라 실질 데이터 노출은 없었지만, PUBLIC/anon/authenticated에
--       SELECT 권한 자체는 남아 있던 5개 테이블의 그 SELECT grant를 회수한다.
--       (2026-08-13 RLS 사고 대응 backlog #4, 경위·검증: docs/security/2026-08-14-stray-select-grant-5tables.md)
--
-- 대상: auth_accounts, cluster4_line_point_configs, cluster4_roster_card_stats,
--       process_point_awards, week_confirmations
--
-- 배경:
--   - 8/13 RLS 사고 대응 당시 이 5개 테이블은 이미 RLS가 켜져 있어 119개 락다운 대상에는
--     포함되지 않았지만, PUBLIC/anon/authenticated에 SELECT 권한만 남아 있는 상태로 확인돼
--     별도 backlog(#4)로 분리해뒀다.
--   - 2026-08-14 재조사: anon REST 실제 호출 시 5개 전부 `200`+`[]`(RLS가 모든 행 차단, 데이터
--     노출 없음)로 확인. 두 저장소 코드 전수 확인 결과 5개 테이블 모두 소비처가 service_role
--     (`supabaseAdmin`/`createAdminClient()`)뿐이고 브라우저 직접 접근 코드는 0건.
--   - 추적된 migration 파일 어디에도 이 5개 테이블에 대한 명시적 `GRANT SELECT TO anon,
--     authenticated`가 없음(전부 `CREATE TABLE` + `ENABLE RLS`만 존재, week_confirmations는
--     CREATE TABLE 자체가 이 저장소 migration 이력에 없음). **왜 이 권한이 부여돼 있었는지는
--     아직 확정되지 않았다 — "신규 테이블 생성 시 기본 권한(default privileges)으로 자동
--     부여됐을 것"이라는 가설만 세워둔 상태이며, `pg_default_acl`과 테이블 생성 owner를 별도로
--     확인하기 전까지는 확정 원인으로 취급하지 않는다(별도 backlog #6에서 계속 조사).**
--
-- 범위(정확히 이것만 함):
--   - 5개 테이블 각각의 PUBLIC/anon/authenticated SELECT 권한만 회수
--   - RLS·정책·테이블 구조·데이터는 전혀 변경하지 않음
--   - service_role/postgres 권한은 전혀 건드리지 않음(유지)
--   - 다른 테이블·함수·정책 변경 없음
--
-- 안전장치: 적용 직전 테이블별로 "RLS 활성화 / 정책 0개 / service_role SELECT·INSERT·UPDATE 보유"를
--           재확인하고, 하나라도 예상과 다르면 예외를 던져 트랜잭션 전체를 중단한다.
--           (anon/authenticated가 "지금 SELECT를 갖고 있어야 한다"는 조건은 넣지 않았다 — 이미
--           회수된 상태에서 재실행해도 안전해야 하므로.)
-- 재실행: REVOKE는 이미 그 상태여도 에러 없이 끝나므로 이 파일은 몇 번 다시 실행해도 안전하다(멱등).
--
-- 운영 DB 적용 이력: 2026-08-14, 이 파일과 동일한 SQL을 스크립트로 직접 실행해 적용 완료.
--                    적용 후 anon REST 실제 호출 결과 5개 테이블 전부 HTTP 401 / 42501
--                    permission denied로 전환됨을 실측 확인함(적용 전엔 200+빈 배열).
--
-- 8/13, 8/14(set_crew_organization, apply_week_open_confirm) 마이그레이션 모두와 완전히
-- 별개이며 어느 것도 수정하지 않는다.

BEGIN;

DO $guard$
DECLARE
  t text;
  v_rls boolean;
  v_policy_count integer;
BEGIN
  FOREACH t IN ARRAY ARRAY['auth_accounts','cluster4_line_point_configs',
                            'cluster4_roster_card_stats','process_point_awards','week_confirmations']
  LOOP
    SELECT c.relrowsecurity INTO v_rls
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname=t;

    IF v_rls IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'ABORT: %의 RLS가 예상(true)과 다름(실제 %) — 마이그레이션 중단', t, v_rls;
    END IF;

    SELECT count(*) INTO v_policy_count FROM pg_policies WHERE schemaname='public' AND tablename=t;
    IF v_policy_count <> 0 THEN
      RAISE EXCEPTION 'ABORT: %의 정책 개수가 예상(0)과 다름(실제 %) — 마이그레이션 중단', t, v_policy_count;
    END IF;

    IF NOT (has_table_privilege('service_role', 'public.'||t, 'SELECT')
            AND has_table_privilege('service_role', 'public.'||t, 'INSERT')
            AND has_table_privilege('service_role', 'public.'||t, 'UPDATE')) THEN
      RAISE EXCEPTION 'ABORT: %의 service_role 권한이 예상과 다름 — 마이그레이션 중단', t;
    END IF;
  END LOOP;
END
$guard$;

-- 핵심 조치: 5개 테이블 각각 PUBLIC/anon/authenticated의 SELECT만 회수(service_role/postgres 불변)
REVOKE SELECT ON TABLE public.auth_accounts               FROM PUBLIC, anon, authenticated;
REVOKE SELECT ON TABLE public.cluster4_line_point_configs FROM PUBLIC, anon, authenticated;
REVOKE SELECT ON TABLE public.cluster4_roster_card_stats  FROM PUBLIC, anon, authenticated;
REVOKE SELECT ON TABLE public.process_point_awards        FROM PUBLIC, anon, authenticated;
REVOKE SELECT ON TABLE public.week_confirmations           FROM PUBLIC, anon, authenticated;

COMMIT;

-- ─────────────────────────────────────────────────────────────────────────
-- ROLLBACK (참고용 — 이 트랜잭션에는 포함되지 않으며 실행되지 않는다. 이번 조치가
-- 실제로 다른 기능을 깨뜨렸다고 확인된 경우에만 아래 주석을 해제해 별도로 실행할 것.
-- 실행 시 5개 테이블의 anon/authenticated SELECT가 다시 열린다 — 단, RLS·정책은 여전히
-- 0개라 즉시 데이터가 노출되는 것은 아니다.)
--
-- BEGIN;
-- GRANT SELECT ON TABLE public.auth_accounts               TO anon, authenticated;
-- GRANT SELECT ON TABLE public.cluster4_line_point_configs TO anon, authenticated;
-- GRANT SELECT ON TABLE public.cluster4_roster_card_stats  TO anon, authenticated;
-- GRANT SELECT ON TABLE public.process_point_awards        TO anon, authenticated;
-- GRANT SELECT ON TABLE public.week_confirmations           TO anon, authenticated;
-- COMMIT;
-- ─────────────────────────────────────────────────────────────────────────
