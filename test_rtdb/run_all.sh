#!/bin/bash
# 크루 실시간 위치를 Realtime Database(RTDB)로 옮기는 작업의 테스트를 차례로 돌리고, 끝에 결과를 요약합니다.
# 계획서: docs/realtime-location-plan.md
#
# 실행 (Runnery 폴더에서):
#   bash test_rtdb/run_all.sh      전체(9단계 검사까지)
#   bash test_rtdb/run_all.sh 3    3단계 검사까지: 앱 오류 검사 + 앱 테스트
#   bash test_rtdb/run_all.sh 6    6단계 검사까지: + 서버 함수 테스트 + 연습 서버에서 규칙·서버 함수·더미 20명 측정
#   bash test_rtdb/run_all.sh 9    9단계 검사까지(전체와 같음): + 마무리 확인
#
# 6단계 검사는 연습 서버를 잠깐 켰다 끕니다(2~3분). 이미 켜진 연습 서버가 있으면 문 번호가 겹쳐서 멈춥니다.
# 저장해 둔 연습 데이터(emulator-data/)는 쓰지 않습니다.
cd "$(dirname "$0")/.."
STAGE="${1:-9}"
case "$STAGE" in 3|6|9) ;; *) echo "단계는 3, 6, 9 중 하나예요"; exit 2 ;; esac

# 연습 서버(Java 21)는 brew로 설치돼 있지만 기본 경로에 없어서 여기서만 붙입니다(tool/emulator.sh와 같음).
export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"

NAMES=()
RESULTS=()
FAILED=0

run() {
  local name="$1"
  shift
  echo
  echo "━━━━━━━━ $name ━━━━━━━━"
  if "$@"; then
    NAMES+=("$name")
    RESULTS+=("통과")
  else
    NAMES+=("$name")
    RESULTS+=("실패")
    FAILED=1
  fi
}

skip() {
  NAMES+=("$1")
  RESULTS+=("건너뜀: $2")
  FAILED=1
}

# 연습 서버가 쓰는 문 중 이미 열린 것.
busy_ports() {
  local busy=()
  for port in 4000 4400 4500 5001 8085 9000 9099; do
    if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then busy+=("$port"); fi
  done
  echo "${busy[*]}"
}

# ── 3단계 검사 ──
run "앱 오류 검사(flutter analyze, 참고 표시는 제외)" flutter analyze --no-fatal-infos
run "앱 테스트 전체(flutter test, rtdb_live_test 포함)" flutter test

# ── 6단계 검사 ──
if [ "$STAGE" -ge 6 ]; then
  run "서버 함수 테스트(npm test)" bash -c "cd functions && npm test"
  BUSY="$(busy_ports)"
  if [ -n "$BUSY" ]; then
    echo
    echo "연습 서버 문($BUSY)이 이미 쓰이고 있어요. 켜 둔 연습 서버를 끄고(그 창에서 Ctrl + C) 다시 실행해 주세요."
    skip "6단계 검사(규칙·서버 함수·더미 20명)" "연습 서버가 켜져 있음"
  else
    run "6단계 검사(규칙·서버 함수·더미 20명)" \
      firebase emulators:exec --only auth,firestore,functions,database --project runnery-f0faf \
      "node --test --test-reporter=spec test_rtdb/step6.test.js"
  fi
fi

# ── 9단계 검사 ──
if [ "$STAGE" -ge 9 ]; then
  run "9단계 검사(마무리 확인)" node --test --test-reporter=spec test_rtdb/step9.test.js
fi

echo
echo "━━━━━━━━ 결과 요약 (${STAGE}단계 검사까지) ━━━━━━━━"
for i in "${!NAMES[@]}"; do
  printf '  [%s] %s\n' "${RESULTS[$i]}" "${NAMES[$i]}"
done
if [ "$FAILED" -eq 0 ]; then
  echo "모두 통과했어요."
else
  echo "실패하거나 건너뛴 항목이 있어요. 위쪽 기록에서 그 항목을 찾아 보세요."
fi
exit "$FAILED"
