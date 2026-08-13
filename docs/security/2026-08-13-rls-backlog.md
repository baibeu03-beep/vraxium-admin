# RLS 후속 작업 백로그 (2026-08-13 사고 대응에서 분리)

전부 미적용 상태. 각 항목은 개별 승인 후 진행한다. 이 문서 자체는 아무것도 변경하지 않는다.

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

## 4. SELECT GRANT만 남고 정책 없는 5개 테이블
- 대상: `auth_accounts`, `cluster4_line_point_configs`, `cluster4_roster_card_stats`, `process_point_awards`, `week_confirmations`
- 현재 상태: RLS 켜져 있고 정책 0개라 anon/authenticated로 조회해도 빈 배열만 반환(실측 확인, 데이터 노출 없음).
- 이슈: 나중에 실수로 permissive 정책이 붙으면 그 즉시 열리는 잠재 위험.
- 제안(미확정): `REVOKE SELECT ... FROM anon, authenticated;` 5줄로 정리, 데이터 노출 없는 상태에서의 정리라 시급성 낮음.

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
- 결정 필요 3가지: (1) 실DB 야간 CI를 둘지 (2) 둔다면 service_role 대신 읽기 전용 별도 role을 새로 만들지 (3) 허용목록 관리 방식.
