-- 2026-08-13_rls_security_incident_remediation.sql
-- ============================================================================
-- RLS 긴급 보안 사고 대응 — 실제 운영 DB에 이미 적용된 SQL의 재현 가능한 기록.
--
-- 배경: Supabase Security Advisor의 rls_disabled_in_public 경고를 조사하던 중,
--   public 스키마 사실상 전체 테이블(129개)에 anon/authenticated 가 SELECT 뿐 아니라
--   INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER 까지 전부 부여돼 있고, 그중 100개+22개
--   (=122개)는 RLS 자체가 꺼져 있어 사실상 누구나 anon key 만으로 대부분의 테이블을 읽고
--   쓸 수 있는 상태였음이 확인됨. 조사 과정에서 뷰 2개(admin_crew_list_view, crew_list_view)
--   중 crew_list_view 가 실제 마이그레이션 정의와 다르게(레포 밖에서 재정의된 것으로 추정)
--   user_profiles 의 민감 컬럼(이메일/전화/생년월일/주소 등)을 anon key 로 무필터 노출하고
--   있음도 실측으로 확인됨.
--
-- 적용 일시(운영 DB, 사용자가 Supabase SQL Editor 에서 직접 실행): 2026-08-13
-- 적용 전 상태 스냅샷: 보관하지 않음(PRE-CHECK 조회 결과를 별도 저장하지 않았음 — 감사기록에
--   명시적으로 남기는 항목).
--
-- 이 파일은 4단계로 구성되며, 실제 적용 순서와 동일하다. 전부 idempotent —
--   REVOKE/GRANT 는 현재 권한 상태와 무관하게 안전하게 재실행 가능, ALTER TABLE ... ENABLE
--   ROW LEVEL SECURITY 는 이미 켜져 있어도 에러 없이 통과, CREATE POLICY 는 DROP POLICY
--   IF EXISTS 로 먼저 제거 후 재생성한다.
--
-- 영향받지 않은 것(전부 이 파일의 어떤 문장에도 등장하지 않음):
--   - service_role, postgres 권한
--   - 기존 데이터, 기반 테이블 구조
--   - admin_crew_list_view (조사만 하고 현재 상태 유지 — 별도 backlog 항목)
--   - get_week_status_counts RPC (별도 승인 대기)
--   - SELECT GRANT 만 남고 정책 없는 5개 테이블(auth_accounts, cluster4_line_point_configs,
--     cluster4_roster_card_stats, process_point_awards, week_confirmations) — RLS 로 이미
--     행 자체가 차단돼 데이터 노출은 없음, 정리는 별도 backlog
--
-- 의존성: 없음(모든 대상 테이블은 이 시점 이전에 이미 존재).
-- ============================================================================


-- ════════════════════════════════════════════════════════════════════════════
-- PHASE 1 — 파괴적·변경 권한 우선 차단 (public 일반/partitioned 테이블 129개,
--   anon/authenticated 에서 INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER 6종 회수)
-- SELECT 는 이 단계에서 건드리지 않음(admin_users/activity_types 브라우저 직접 조회 보존).
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public._backup_cumulative_points_20260528 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public._backup_transition_uws_20260720 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public._backup_transition_weeks_20260720 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.activity_types FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.admin_page_help_contents FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.admin_users FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.applicants FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.auth_accounts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.automation_run_log FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.career_project_weeks FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.career_projects FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.career_records FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_career_line_evaluations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_competency_applications FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_competency_line_masters FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_competency_opening_logs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_extension_periods FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_line_drafts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_line_evaluations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_line_masters FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_opening_logs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_part_submission_cells FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_part_submissions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_team_overall FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_team_overall_cells FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_team_overall_opened_lines FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_experience_team_overall_outputs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_enhancement_overrides FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_opening_logs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_point_configs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_second_entry_overrides FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_submissions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_line_targets FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_lines FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_roster_card_stats FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_team_halves FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_team_parts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_team_week_position_overrides FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_teams FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_finalize_run_crew_results FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_finalize_run_team_results FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_finalize_runs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_opening_config_versions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_opening_configs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_week_org_result_states FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_weekly_card_snapshots FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_weekly_pms_activity FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.cluster4_weekly_ranking_exceptions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.crew_code_log FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.crew_management_notes FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.crew_personal_rest_periods FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.legacy_crew_import FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.legacy_event_logs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.legacy_pms_restuser_archive FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.legacy_point_ledger FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.line_opening_windows FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.line_registrations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.official_rest_periods FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.official_rest_weeks FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.operator_markers FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.org_week_thresholds FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.organization_resume_card_settings FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.organizations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.permissions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.portfolio_channel_cards FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.portfolio_top_cards FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_acts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_check_logs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_check_review_recipients FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_check_statuses FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_check_windows FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_irregular_acts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_line_groups FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.process_point_awards FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.qa_action_log FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.qa_org_week_thresholds FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.qa_run_now_log FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.qa_weeks_state FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.reputation_keywords FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.reputation_score_keys FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.role_permissions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.role_permissions_audit FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.schools FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.season_definitions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.season_reputations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.seasons FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.site_resume_card_settings FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.test_user_markers FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_activity_details FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_club_rank_frozen FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_cluster2 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_cumulative_points FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_edit_windows FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_educations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_grade_stats FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_growth_stats FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_growth_status_audit FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_introductions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_memberships FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_position_histories FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_profiles FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_resume_card_settings FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_review_links FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_role_audit FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_season_histories FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_season_statuses FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_week_grade_histories FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_week_statuses FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_weekly_points FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.users FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_manifest FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_process_point_awards FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_roster_card_stats FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_user_cumulative_points FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_user_weekly_points FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_point_recovery_backup_20260726_weekly_card_snapshots FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_recovery_chunk_manifest_20260726 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.uwp_recovery_staging_20260726 FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.vacation_requests FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.week_auto_action_log FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.week_confirmations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_colleagues FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_league_member_start FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_league_roster_orgs FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_league_success_overrides FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_reputations FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weekly_reviews FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.weeks FROM anon, authenticated;

COMMIT;


-- ════════════════════════════════════════════════════════════════════════════
-- PHASE 2 — admin_users 긴급 개별 조치
-- anon 은 SELECT 를 포함해 완전 차단, authenticated 는 본인 행(id = auth.uid())만 허용.
-- 근거: components/admin/LoginForm.tsx 가 signInWithPassword() 직후 같은 세션으로
--   admin_users 본인 행(id, role, is_active)만 조회 — anon(비로그인) 경로는 불필요.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

REVOKE SELECT ON TABLE public.admin_users FROM anon;

ALTER TABLE public.admin_users ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS admin_users_select_own ON public.admin_users;
CREATE POLICY admin_users_select_own ON public.admin_users
  FOR SELECT TO authenticated
  USING (id = auth.uid());
-- INSERT/UPDATE/DELETE 정책 없음 — 계정 관리는 app/api/admin/accounts(service_role)만 담당

COMMIT;


-- ════════════════════════════════════════════════════════════════════════════
-- PHASE 3 — Stage 2: RLS 활성화 (119개 서버 전용 락다운 + activity_types/weeks 공개정책)
-- 대상 119개는 코드 전수 조사로 브라우저 직접 접근이 전혀 없음이 확인된 테이블.
-- activity_types, weeks 는 크루 앱에서 실제 브라우저 직접 조회가 확인돼(PII 없음) 공개 유지.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

REVOKE SELECT ON TABLE public._backup_cumulative_points_20260528 FROM anon, authenticated;
ALTER TABLE public._backup_cumulative_points_20260528 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public._backup_transition_uws_20260720 FROM anon, authenticated;
ALTER TABLE public._backup_transition_uws_20260720 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public._backup_transition_weeks_20260720 FROM anon, authenticated;
ALTER TABLE public._backup_transition_weeks_20260720 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.admin_page_help_contents FROM anon, authenticated;
ALTER TABLE public.admin_page_help_contents ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.applicants FROM anon, authenticated;
ALTER TABLE public.applicants ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.automation_run_log FROM anon, authenticated;
ALTER TABLE public.automation_run_log ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.career_project_weeks FROM anon, authenticated;
ALTER TABLE public.career_project_weeks ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.career_projects FROM anon, authenticated;
ALTER TABLE public.career_projects ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.career_records FROM anon, authenticated;
ALTER TABLE public.career_records ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_career_line_evaluations FROM anon, authenticated;
ALTER TABLE public.cluster4_career_line_evaluations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_competency_applications FROM anon, authenticated;
ALTER TABLE public.cluster4_competency_applications ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_competency_line_masters FROM anon, authenticated;
ALTER TABLE public.cluster4_competency_line_masters ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_competency_opening_logs FROM anon, authenticated;
ALTER TABLE public.cluster4_competency_opening_logs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_extension_periods FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_extension_periods ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_line_drafts FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_line_drafts ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_line_evaluations FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_line_evaluations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_line_masters FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_line_masters ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_opening_logs FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_opening_logs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_part_submission_cells FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_part_submission_cells ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_part_submissions FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_part_submissions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_team_overall FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_team_overall ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_team_overall_cells FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_team_overall_cells ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_team_overall_opened_lines FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_team_overall_opened_lines ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_experience_team_overall_outputs FROM anon, authenticated;
ALTER TABLE public.cluster4_experience_team_overall_outputs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_line_enhancement_overrides FROM anon, authenticated;
ALTER TABLE public.cluster4_line_enhancement_overrides ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_line_opening_logs FROM anon, authenticated;
ALTER TABLE public.cluster4_line_opening_logs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_line_second_entry_overrides FROM anon, authenticated;
ALTER TABLE public.cluster4_line_second_entry_overrides ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_line_submissions FROM anon, authenticated;
ALTER TABLE public.cluster4_line_submissions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_line_targets FROM anon, authenticated;
ALTER TABLE public.cluster4_line_targets ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_lines FROM anon, authenticated;
ALTER TABLE public.cluster4_lines ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_team_halves FROM anon, authenticated;
ALTER TABLE public.cluster4_team_halves ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_team_parts FROM anon, authenticated;
ALTER TABLE public.cluster4_team_parts ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_team_week_position_overrides FROM anon, authenticated;
ALTER TABLE public.cluster4_team_week_position_overrides ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_teams FROM anon, authenticated;
ALTER TABLE public.cluster4_teams ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_finalize_run_crew_results FROM anon, authenticated;
ALTER TABLE public.cluster4_week_finalize_run_crew_results ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_finalize_run_team_results FROM anon, authenticated;
ALTER TABLE public.cluster4_week_finalize_run_team_results ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_finalize_runs FROM anon, authenticated;
ALTER TABLE public.cluster4_week_finalize_runs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_opening_config_versions FROM anon, authenticated;
ALTER TABLE public.cluster4_week_opening_config_versions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_opening_configs FROM anon, authenticated;
ALTER TABLE public.cluster4_week_opening_configs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_week_org_result_states FROM anon, authenticated;
ALTER TABLE public.cluster4_week_org_result_states ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_weekly_pms_activity FROM anon, authenticated;
ALTER TABLE public.cluster4_weekly_pms_activity ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.cluster4_weekly_ranking_exceptions FROM anon, authenticated;
ALTER TABLE public.cluster4_weekly_ranking_exceptions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.crew_code_log FROM anon, authenticated;
ALTER TABLE public.crew_code_log ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.crew_management_notes FROM anon, authenticated;
ALTER TABLE public.crew_management_notes ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.crew_personal_rest_periods FROM anon, authenticated;
ALTER TABLE public.crew_personal_rest_periods ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.legacy_crew_import FROM anon, authenticated;
ALTER TABLE public.legacy_crew_import ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.legacy_event_logs FROM anon, authenticated;
ALTER TABLE public.legacy_event_logs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.legacy_point_ledger FROM anon, authenticated;
ALTER TABLE public.legacy_point_ledger ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.line_opening_windows FROM anon, authenticated;
ALTER TABLE public.line_opening_windows ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.line_registrations FROM anon, authenticated;
ALTER TABLE public.line_registrations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.official_rest_periods FROM anon, authenticated;
ALTER TABLE public.official_rest_periods ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.official_rest_weeks FROM anon, authenticated;
ALTER TABLE public.official_rest_weeks ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.operator_markers FROM anon, authenticated;
ALTER TABLE public.operator_markers ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.org_week_thresholds FROM anon, authenticated;
ALTER TABLE public.org_week_thresholds ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.organization_resume_card_settings FROM anon, authenticated;
ALTER TABLE public.organization_resume_card_settings ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.organizations FROM anon, authenticated;
ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.permissions FROM anon, authenticated;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.portfolio_channel_cards FROM anon, authenticated;
ALTER TABLE public.portfolio_channel_cards ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.portfolio_top_cards FROM anon, authenticated;
ALTER TABLE public.portfolio_top_cards ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_acts FROM anon, authenticated;
ALTER TABLE public.process_acts ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_check_logs FROM anon, authenticated;
ALTER TABLE public.process_check_logs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_check_review_recipients FROM anon, authenticated;
ALTER TABLE public.process_check_review_recipients ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_check_statuses FROM anon, authenticated;
ALTER TABLE public.process_check_statuses ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_check_windows FROM anon, authenticated;
ALTER TABLE public.process_check_windows ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_irregular_acts FROM anon, authenticated;
ALTER TABLE public.process_irregular_acts ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.process_line_groups FROM anon, authenticated;
ALTER TABLE public.process_line_groups ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.qa_action_log FROM anon, authenticated;
ALTER TABLE public.qa_action_log ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.qa_org_week_thresholds FROM anon, authenticated;
ALTER TABLE public.qa_org_week_thresholds ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.qa_run_now_log FROM anon, authenticated;
ALTER TABLE public.qa_run_now_log ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.qa_weeks_state FROM anon, authenticated;
ALTER TABLE public.qa_weeks_state ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.reputation_keywords FROM anon, authenticated;
ALTER TABLE public.reputation_keywords ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.reputation_score_keys FROM anon, authenticated;
ALTER TABLE public.reputation_score_keys ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.role_permissions FROM anon, authenticated;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.role_permissions_audit FROM anon, authenticated;
ALTER TABLE public.role_permissions_audit ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.schools FROM anon, authenticated;
ALTER TABLE public.schools ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.season_definitions FROM anon, authenticated;
ALTER TABLE public.season_definitions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.season_reputations FROM anon, authenticated;
ALTER TABLE public.season_reputations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.seasons FROM anon, authenticated;
ALTER TABLE public.seasons ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.site_resume_card_settings FROM anon, authenticated;
ALTER TABLE public.site_resume_card_settings ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.test_user_markers FROM anon, authenticated;
ALTER TABLE public.test_user_markers ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_activity_details FROM anon, authenticated;
ALTER TABLE public.user_activity_details ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_club_rank_frozen FROM anon, authenticated;
ALTER TABLE public.user_club_rank_frozen ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_cluster2 FROM anon, authenticated;
ALTER TABLE public.user_cluster2 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_cumulative_points FROM anon, authenticated;
ALTER TABLE public.user_cumulative_points ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_edit_windows FROM anon, authenticated;
ALTER TABLE public.user_edit_windows ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_educations FROM anon, authenticated;
ALTER TABLE public.user_educations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_grade_stats FROM anon, authenticated;
ALTER TABLE public.user_grade_stats ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_growth_stats FROM anon, authenticated;
ALTER TABLE public.user_growth_stats ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_growth_status_audit FROM anon, authenticated;
ALTER TABLE public.user_growth_status_audit ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_introductions FROM anon, authenticated;
ALTER TABLE public.user_introductions ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_memberships FROM anon, authenticated;
ALTER TABLE public.user_memberships ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_position_histories FROM anon, authenticated;
ALTER TABLE public.user_position_histories ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_profiles FROM anon, authenticated;
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_resume_card_settings FROM anon, authenticated;
ALTER TABLE public.user_resume_card_settings ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_review_links FROM anon, authenticated;
ALTER TABLE public.user_review_links ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_role_audit FROM anon, authenticated;
ALTER TABLE public.user_role_audit ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_season_histories FROM anon, authenticated;
ALTER TABLE public.user_season_histories ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_season_statuses FROM anon, authenticated;
ALTER TABLE public.user_season_statuses ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_week_grade_histories FROM anon, authenticated;
ALTER TABLE public.user_week_grade_histories ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_week_statuses FROM anon, authenticated;
ALTER TABLE public.user_week_statuses ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.user_weekly_points FROM anon, authenticated;
ALTER TABLE public.user_weekly_points ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.users FROM anon, authenticated;
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726 FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_manifest FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_manifest ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_process_point_awards FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_process_point_awards ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_roster_card_stats FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_roster_card_stats ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_user_cumulative_points FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_user_cumulative_points ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_user_weekly_points FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_user_weekly_points ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_point_recovery_backup_20260726_weekly_card_snapshots FROM anon, authenticated;
ALTER TABLE public.uwp_point_recovery_backup_20260726_weekly_card_snapshots ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_recovery_chunk_manifest_20260726 FROM anon, authenticated;
ALTER TABLE public.uwp_recovery_chunk_manifest_20260726 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.uwp_recovery_staging_20260726 FROM anon, authenticated;
ALTER TABLE public.uwp_recovery_staging_20260726 ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.vacation_requests FROM anon, authenticated;
ALTER TABLE public.vacation_requests ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.week_auto_action_log FROM anon, authenticated;
ALTER TABLE public.week_auto_action_log ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_colleagues FROM anon, authenticated;
ALTER TABLE public.weekly_colleagues ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_league_member_start FROM anon, authenticated;
ALTER TABLE public.weekly_league_member_start ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_league_roster_orgs FROM anon, authenticated;
ALTER TABLE public.weekly_league_roster_orgs ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_league_success_overrides FROM anon, authenticated;
ALTER TABLE public.weekly_league_success_overrides ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_reputations FROM anon, authenticated;
ALTER TABLE public.weekly_reputations ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON TABLE public.weekly_reviews FROM anon, authenticated;
ALTER TABLE public.weekly_reviews ENABLE ROW LEVEL SECURITY;

-- activity_types: 공개 카탈로그(크루 앱 브라우저 직접 조회 실사용 확인됨, PII 없음)
ALTER TABLE public.activity_types ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS activity_types_public_read ON public.activity_types;
CREATE POLICY activity_types_public_read ON public.activity_types
  FOR SELECT TO anon, authenticated
  USING (true);

-- weeks: 공개 카탈로그(크루 앱 브라우저 직접 조회 6곳 확인됨, PII 없음)
ALTER TABLE public.weeks ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS weeks_public_read ON public.weeks;
CREATE POLICY weeks_public_read ON public.weeks
  FOR SELECT TO anon, authenticated
  USING (true);

COMMIT;


-- ════════════════════════════════════════════════════════════════════════════
-- PHASE 4 — crew_list_view 긴급 잠금
-- 실DB 라이브 정의가 마이그레이션 문서와 다름(user_profiles 직접 소스, CTE+윈도우함수 —
-- 레포 밖에서 재정의된 것으로 추정, 원 변경 주체·시점은 코드로 특정 불가). anon/authenticated
-- 에 SELECT 포함 7종 권한 전부가 부여돼 있었고 anon key로 730행(UUID·이름·생년월일·주소·
-- 이메일 등)이 무필터 노출됨을 실측 확인. 두 저장소 코드 조사 결과 이 뷰의 소비처 5곳은
-- 전부 service_role(createAdminClient/supabaseAdmin) 경유이며 브라우저 직접 접근 0건.
-- 뷰는 CTE·윈도우 함수를 포함해 구조적으로 auto-updatable 하지 않음(REVOKE 는 방어적 조치).
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

REVOKE ALL ON TABLE public.crew_list_view FROM anon, authenticated;
-- service_role, postgres 는 이 문장에 등장하지 않음(권한 불변)
-- 뷰 정의(CREATE/DROP), 기반 테이블(user_profiles, user_cumulative_points), 데이터는 변경 없음

COMMIT;
