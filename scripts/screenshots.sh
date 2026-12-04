#!/usr/bin/env bash
# App Store 스크린샷을 언어별로 만든다. 6.9인치(iPhone 17 Pro Max, 1320x2868) 한 벌이면 다른 크기는 App Store가 줄여 쓴다.
#
# 준비물
#   - release/screenshots/photos/final/  : scripts/fetch_screenshot_photos.py assemble 결과 (음식·반려동물·풍경 순서)
#   - FEWSHOT_MODEL_PATH                 : embeddinggemma-2-text-vision-440m.litertlm 파일 경로 (AI 검토 화면용)
#
# 사용
#   FEWSHOT_MODEL_PATH=/path/model.litertlm scripts/screenshots.sh            # 35개 언어 전부
#   FEWSHOT_MODEL_PATH=/path/model.litertlm scripts/screenshots.sh ko en      # 일부 언어만 (앱 언어 코드)
#
# 결과: fastlane/screenshots/<App Store 언어>/NN-<화면>.png  (fastlane deliver가 그대로 올린다)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PHOTOS="$ROOT/release/screenshots/photos/final"
MODEL="${FEWSHOT_MODEL_PATH:?FEWSHOT_MODEL_PATH에 모델 파일 경로를 지정한다}"
OUT="$ROOT/fastlane/screenshots"
WORK="$ROOT/build/screenshots"
DERIVED="$WORK/DerivedData"
DEVICE_NAME="Fewshot Screenshots (iPhone 17 Pro Max)"
DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max"
BUNDLE_ID=$(sed -n 's/^APP_BUNDLE_ID = //p' "$ROOT/Config/App.xcconfig")
# PhotoClass.suggestions 번호: 2 음식, 4 반려동물, 3 풍경 (사진 세트의 순서와 같아야 한다)
CLASSES="2,4,3"

# 앱 언어 코드 → App Store(fastlane) 언어 폴더
locale_dir() {
  case "$1" in
    en) echo en-US ;; ar) echo ar-SA ;; de) echo de-DE ;; es) echo es-ES ;; es-419) echo es-MX ;;
    fr) echo fr-FR ;; nb) echo no ;; nl) echo nl-NL ;; *) echo "$1" ;;
  esac
}
ALL_LANGS="en ko ja zh-Hans zh-Hant es es-419 fr de it pt-BR pt-PT nl sv da nb fi pl cs sk hu ro hr el tr ru uk ar he hi th vi id ms ca"
LANGS="${*:-$ALL_LANGS}"

# 화면 이름 → 스토어 순서 (UI 테스트가 남기는 이름 중 스토어에 올릴 것만)
CURATED="sort:01 sort-after-auto:02 camera:03 gallery:04 onboarding-intro:05 onboarding-classes:06"

mkdir -p "$WORK" "$OUT"

# 1. 전용 시뮬레이터 (사진 보관함을 스크린샷용 사진만으로 유지한다)
SIM=$(xcrun simctl list devices -j | python3 -I -c "
import json,sys
d=json.load(sys.stdin)['devices']
print(next((x['udid'] for r in d.values() for x in r if x['name']==sys.argv[1] and x['isAvailable']), ''))" "$DEVICE_NAME")
if [ -z "$SIM" ]; then
  RUNTIME=$(xcrun simctl list runtimes -j | python3 -I -c "
import json,sys
r=[x for x in json.load(sys.stdin)['runtimes'] if x['platform']=='iOS' and x['isAvailable']]
print(sorted(r, key=lambda x: [int(p) for p in x['version'].split('.')])[-1]['identifier'])")
  SIM=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME")
  NEW_DEVICE=1
fi
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
if [ "${NEW_DEVICE:-0}" = 1 ]; then
  xcrun simctl addmedia "$SIM" "$PHOTOS"/*.jpg
fi
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 --operatorName ""
xcrun simctl ui "$SIM" appearance light

# 2. 한 번만 빌드
xcodebuild -project "$ROOT/Fewshot.xcodeproj" -scheme Fewshot -destination "id=$SIM" \
  -derivedDataPath "$DERIVED" build-for-testing -quiet
APP=$(find "$DERIVED/Build/Products" -maxdepth 2 -name "*.app" -path "*iphonesimulator*" ! -name "*Runner*" | head -1)

# 3. 언어마다 새로 설치 → 모델 넣기 → 워크스루 UI 테스트로 캡처
for LANG_CODE in $LANGS; do
  DIR=$(locale_dir "$LANG_CODE")
  RAW="$WORK/raw/$DIR"
  rm -rf "$RAW" && mkdir -p "$RAW"
  echo "== $LANG_CODE → $DIR"

  xcrun simctl uninstall "$SIM" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl install "$SIM" "$APP"
  # 다른 UI 테스트가 사진 권한을 거부해 두었을 수 있다.
  xcrun simctl privacy "$SIM" grant photos "$BUNDLE_ID"
  DATA=$(xcrun simctl get_app_container "$SIM" "$BUNDLE_ID" data)
  mkdir -p "$DATA/Library/Application Support/Models"
  cp "$MODEL" "$DATA/Library/Application Support/Models/"

  TEST_RUNNER_FEWSHOT_UI_LANG="$LANG_CODE" \
  TEST_RUNNER_FEWSHOT_UI_CLASSES="$CLASSES" \
  TEST_RUNNER_FEWSHOT_UI_LABEL=1 \
  TEST_RUNNER_FEWSHOT_UI_NO_ADS=1 \
  TEST_RUNNER_FEWSHOT_SCREENSHOT_DIR="$RAW" \
  xcodebuild -project "$ROOT/Fewshot.xcodeproj" -scheme Fewshot -destination "id=$SIM" \
    -derivedDataPath "$DERIVED" test-without-building \
    -only-testing:FewshotUITests/WalkthroughUITests/testWalkthrough -quiet || echo "!! $LANG_CODE: UI 테스트 실패 (캡처된 화면만 사용)"

  rm -rf "${OUT:?}/$DIR" && mkdir -p "$OUT/$DIR"
  for item in $CURATED; do
    name=${item%%:*}; order=${item##*:}
    shot=$(ls "$RAW" | grep -E -- "-[0-9]+-$name\.png$" | head -1 || true)
    if [ -n "$shot" ]; then
      cp "$RAW/$shot" "$OUT/$DIR/$order-$name.png"
    else
      echo "!! $LANG_CODE: '$name' 화면이 없다"
    fi
  done
done

xcrun simctl status_bar "$SIM" clear
echo "done → $OUT"
