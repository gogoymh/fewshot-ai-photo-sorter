#!/usr/bin/env bash
# 출시 전 점검. 실패 항목이 있으면 종료 코드 1.
#
#   scripts/release_preflight.sh            # 점검만
#   scripts/release_preflight.sh --archive  # Release 아카이브 빌드까지 (build/Fewshot.xcarchive)
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
FAIL=0
WARN=0
ok()   { echo "  ✓ $1"; }
fail() { echo "  ✗ $1"; FAIL=1; }
warn() { echo "  ! $1"; WARN=1; }
setting() { sed -n "s/^$1 = //p" Config/App.xcconfig; }

echo "앱 설정 (Config/App.xcconfig)"
BUNDLE_ID=$(setting APP_BUNDLE_ID)
NAME=$(setting APP_DISPLAY_NAME)
echo "  · 이름 $NAME, 번들 ID $BUNDLE_ID"
[[ "$BUNDLE_ID" == com.example.* ]] && fail "번들 ID가 예시 값이다" || ok "번들 ID"
# 출시 빌드의 AdMob ID. Google 공식 테스트 ID(ca-app-pub-3940256099942544)로는 수익이 나지 않는다.
# 개발 빌드는 일부러 테스트 ID를 쓰므로 Release 설정만 본다.
RELEASE_SETTINGS=$(xcodebuild -project Fewshot.xcodeproj -scheme Fewshot -configuration Release -showBuildSettings 2>/dev/null)
release_setting() { echo "$RELEASE_SETTINGS" | awk -F' = ' -v key="$1" '$1 ~ "^ +"key"$" {print $2; exit}'; }
GAD_APP=$(release_setting GAD_APPLICATION_ID)
GAD_UNIT=$(release_setting GAD_NATIVE_AD_UNIT_ID)
GAD_REWARDED=$(release_setting GAD_REWARDED_AD_UNIT_ID)
if [[ "$GAD_APP" == ca-app-pub-*~* && "$GAD_APP" != *3940256099942544* ]]; then
  ok "AdMob 앱 ID (Release) $GAD_APP"
else
  fail "Release 빌드의 AdMob 앱 ID가 실제 값이 아니다: $GAD_APP"
fi
if [[ "$GAD_UNIT" == ca-app-pub-*/* && "$GAD_UNIT" != *3940256099942544* ]]; then
  ok "AdMob 네이티브 광고 단위 ID (Release) $GAD_UNIT"
else
  fail "Release 빌드의 네이티브 광고 단위 ID가 아직 테스트 값이다 (Config/App.xcconfig의 GAD_NATIVE_AD_UNIT_ID[config=Release])"
fi
if [[ "$GAD_REWARDED" == ca-app-pub-*/* && "$GAD_REWARDED" != *3940256099942544* ]]; then
  ok "AdMob 보상형 광고 단위 ID (Release) $GAD_REWARDED"
else
  fail "Release 빌드의 보상형 광고 단위 ID가 아직 테스트 값이다 (Config/App.xcconfig의 GAD_REWARDED_AD_UNIT_ID[config=Release])"
fi
VERSION=$(grep -m1 "MARKETING_VERSION" Fewshot.xcodeproj/project.pbxproj | sed 's/.*= \(.*\);/\1/')
BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION" Fewshot.xcodeproj/project.pbxproj | sed 's/.*= \(.*\);/\1/')
echo "  · 버전 $VERSION ($BUILD). 같은 버전으로 다시 올릴 때는 빌드 번호를 올린다."

echo "Info.plist·개인정보"
for key in NSPhotoLibraryUsageDescription NSPhotoLibraryAddUsageDescription NSCameraUsageDescription \
           NSMicrophoneUsageDescription NSUserTrackingUsageDescription ITSAppUsesNonExemptEncryption SKAdNetworkItems; do
  grep -q "<key>$key</key>" Fewshot/Info.plist && ok "$key" || fail "$key 없음"
done
[ -f Fewshot/PrivacyInfo.xcprivacy ] && ok "PrivacyInfo.xcprivacy" || fail "PrivacyInfo.xcprivacy 없음"

echo "인앱 결제 (Config/Fewshot.storekit)"
for product in pro.monthly pro.yearly pro.lifetime; do
  grep -q "\"$BUNDLE_ID.$product\"" Config/Fewshot.storekit && ok "$BUNDLE_ID.$product" \
    || fail "$BUNDLE_ID.$product 가 StoreKit 설정에 없음 (App Store Connect에도 같은 ID로 만든다)"
done

echo "번역"
python3 -I scripts/check_strings.py Fewshot/Localizable.xcstrings Fewshot/InfoPlist.xcstrings | sed 's/^/  /' \
  && ok "문자열 카탈로그" || fail "번역이 빠진 문자열이 있다"
ACK="Pseudo Lab No-More-Slops"
grep -q "No-More-Slops" Fewshot/Localizable.xcstrings && ok "앱 안 Acknowledgement" || fail "앱 안에 Acknowledgement가 없다"

echo "App Store 메타데이터 (fastlane/metadata)"
python3 -I scripts/check_metadata.py fastlane/metadata --expect 35 | sed 's/^/  /' \
  && ok "메타데이터" || fail "메타데이터 오류"
missing_ack=$(for d in fastlane/metadata/*/; do f="$d/description.txt"; [ -f "$f" ] && ! grep -q "No-More-Slops" "$f" && basename "$d"; done)
[ -z "$missing_ack" ] && ok "설명마다 Acknowledgement" || fail "Acknowledgement가 없는 설명: $missing_ack"
REVIEW=fastlane/metadata/review_information
for field in first_name last_name email_address phone_number; do
  if [ -s "$REVIEW/$field.txt" ] && grep -q '[^[:space:]]' "$REVIEW/$field.txt"; then
    ok "심사 연락처 $field"
  else
    fail "심사 연락처 $field가 비어 있다 ($REVIEW/$field.txt)"
  fi
done

echo "스크린샷 (fastlane/screenshots, 6.9인치 1320x2868)"
shots=0; bad=0; empty=""
for d in fastlane/metadata/*/; do
  locale=$(basename "$d"); [ "$locale" = review_information ] && continue
  count=$(ls "fastlane/screenshots/$locale"/*.png 2>/dev/null | wc -l | tr -d ' ')
  [ "$count" -ge 3 ] || empty="$empty $locale"
  for png in "fastlane/screenshots/$locale"/*.png; do
    [ -f "$png" ] || continue
    shots=$((shots + 1))
    size=$(sips -g pixelWidth -g pixelHeight "$png" 2>/dev/null | awk '/pixel/ {print $2}' | paste -sd x -)
    [ "$size" = "1320x2868" ] || { bad=$((bad + 1)); echo "    $png: $size"; }
  done
done
[ -z "$empty" ] && ok "모든 언어에 3장 이상" || warn "스크린샷이 3장 미만인 언어:$empty (scripts/screenshots.sh)"
[ "$bad" -eq 0 ] && ok "${shots}장 모두 1320x2868" || fail "크기가 다른 스크린샷 ${bad}장"

echo "공개 페이지"
for name in privacy_url support_url marketing_url; do
  url=$(cat "fastlane/metadata/en-US/$name.txt" 2>/dev/null)
  [ -z "$url" ] && { fail "$name 없음"; continue; }
  code=$(curl -s -o /dev/null -w "%{http_code}" -L --max-time 15 "$url")
  [ "$code" = 200 ] && ok "$url" || fail "$url → HTTP $code (GitHub Pages 배포 확인)"
done

if [ "${1:-}" = "--archive" ]; then
  echo "Release 아카이브"
  if xcodebuild -project Fewshot.xcodeproj -scheme Fewshot -configuration Release -destination 'generic/platform=iOS' \
       -archivePath build/Fewshot.xcarchive -allowProvisioningUpdates archive -quiet; then
    ok "build/Fewshot.xcarchive (Xcode Organizer에서 App Store Connect로 업로드)"
  else
    fail "아카이브 실패"
  fi
fi

echo
if [ $FAIL -eq 0 ]; then echo "통과$([ $WARN -eq 1 ] && echo " (경고 있음)")"; else echo "실패 항목이 있다"; fi
exit $FAIL
