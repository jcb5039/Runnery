#!/bin/bash
# 맥 안의 연습 서버(에뮬레이터)를 켭니다. 이 창은 켜 둔 채로 두세요.
#
# 실행 (프로젝트 폴더에서):  bash tool/emulator.sh
# 끄기: 이 창에서 Ctrl + C. 끌 때 데이터가 emulator-data/에 저장되고, 다음에 켤 때 다시 불러옵니다.
#
# - 같은 와이파이의 폰(실험용 앱 '점프 테스트')도 접속할 수 있게 firebase.json에서 0.0.0.0으로 열어 둡니다.
#   처음 켤 때 맥이 'java가 들어오는 연결을 받도록 허용할까요?'라고 물으면 '허용'을 누르세요.
# - 관리 화면(웹 브라우저): http://127.0.0.1:4000
# - 실시간 위치용 Realtime Database(RTDB)는 9000번 문으로 열립니다.
set -e
cd "$(dirname "$0")/.."

# Java 21은 brew로 설치돼 있지만 기본 경로(PATH)에 없어서 여기서만 붙입니다.
export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"

DATA=emulator-data
if [ -d "$DATA" ]; then
  # 저장해 둔 데이터가 있으면 불러오고, 끌 때 다시 저장합니다.
  exec firebase emulators:start --only auth,firestore,functions,database --project runnery-f0faf \
    --import "$DATA" --export-on-exit "$DATA"
else
  # 처음이면 빈 서버로 켜고, 끌 때 저장만 합니다.
  exec firebase emulators:start --only auth,firestore,functions,database --project runnery-f0faf \
    --export-on-exit "$DATA"
fi
