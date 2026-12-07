#!/bin/bash
# 진짜 아이폰에 '점프 테스트'(실험용 앱)를 빌드해서 설치합니다.
#
# 실행 (프로젝트 폴더에서):  bash tool/build_dev_ios.sh
#
# - 진짜 점프 앱과 앱 아이디가 달라서(<내 앱 아이디>.dev) 홈 화면에 따로 생기고, 진짜 앱 기록은 그대로입니다.
# - 이 앱은 진짜 서버가 아니라 맥의 연습 서버(bash tool/emulator.sh)에 연결합니다.
#   폰과 맥이 같은 공유기에 연결돼 있어야 합니다.
# - 처음 열 때 '로컬 네트워크' 허락 창에서 '허용'을 누르세요. 로그인은 이메일만 됩니다(카카오·구글 안 됨,
#   버튼을 누르면 안내만 나옴).
# - 무료 Apple 계정이면 서명이 7일 뒤 만료됩니다. 그러면 이 스크립트를 다시 돌리세요.
set -e
cd "$(dirname "$0")/.."

# 설치할 폰. 다른 폰이면 첫 번째 값으로 넘기세요: bash tool/build_dev_ios.sh <폰 UDID>
DEVICE="${1:-00008120-001919CE0182201E}"

# 폰이 접속할 맥 주소. 숫자 주소(172.30.1.7 등) 대신 같은 망 안의 이름(<맥 이름>.local)을 씁니다.
# 이유: 아이폰은 http 접속을 막는데, Info.plist의 예외(NSAllowsLocalNetworking)는 '.local' 이름만 풀어 주고
#       숫자 주소는 막는 것으로 보입니다(2026-12-01, 숫자 주소로는 앱이 접속을 시도조차 못 함). 이름을 쓰면 맥 주소가 바뀌어도 그대로 됩니다.
HOST="$(scutil --get LocalHostName).local"

# 지금 쓰는 앱 아이디(Signing.local.xcconfig, 없으면 Signing.xcconfig)를 읽어 뒤에 .dev를 붙입니다.
BASE_ID="$(grep -h '^JUMP_BUNDLE_ID' ios/Flutter/Signing.local.xcconfig 2>/dev/null | tail -1 | sed 's/.*= *//')"
if [ -z "$BASE_ID" ]; then
  BASE_ID="$(grep -h '^JUMP_BUNDLE_ID' ios/Flutter/Signing.xcconfig | tail -1 | sed 's/.*= *//')"
fi

# 빌드하는 동안만 앱 아이디·이름을 바꾸는 파일을 만들고, 끝나면(중간에 멈춰도) 지웁니다.
# 이 파일이 남아 있으면 다음 진짜 앱 빌드도 실험용이 되므로 꼭 지웁니다.
DEV_CONFIG=ios/Flutter/Signing.dev.xcconfig
trap 'rm -f "$DEV_CONFIG"' EXIT
cat > "$DEV_CONFIG" <<EOF
// tool/build_dev_ios.sh가 빌드하는 동안만 만드는 파일입니다. 남아 있으면 지워도 됩니다.
JUMP_BUNDLE_ID = $BASE_ID.dev
JUMP_DISPLAY_NAME = 점프 테스트
// 카카오·구글 로그인 뒤 돌아오는 주소를 진짜 앱과 다르게 둡니다. 같으면 아이폰이 진짜 앱 대신
// 이 앱을 열어 진짜 앱의 카카오·구글 로그인이 실패합니다(QA.md 2026-12-03).
JUMP_KAKAO_SCHEME = jump-dev-kakao-off
GOOGLE_REVERSED_CLIENT_ID = jump-dev-google-off
EOF

echo "앱 아이디: $BASE_ID.dev / 연습 서버 주소: $HOST"
flutter build ios --release \
  --dart-define=USE_EMULATOR=true \
  --dart-define=EMULATOR_HOST="$HOST"

# flutter install은 기록을 지우므로 쓰지 않고, 설치만 합니다.
xcrun devicectl device install app --device "$DEVICE" build/ios/iphoneos/Runner.app
echo "설치 끝. 폰 홈 화면에서 '점프 테스트'를 여세요."
