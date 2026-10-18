#!/usr/bin/env bash
# App Store Connect에 빌드와 스토어 자료를 올린다. 심사 제출은 하지 않는다.
#
# 준비
#   - App Store Connect에 앱(번들 ID com.minhyeong.albumate)이 등록돼 있어야 한다.
#   - App Store Connect › 사용자 및 액세스 › 통합 › App Store Connect API에서 키(역할: 앱 관리)를 만들고
#     .p8 파일을 받아 둔다. 키는 git에 넣지 않는다.
#   - 문구·스크린샷 업로드에는 fastlane이 필요하다 (brew install fastlane).
#
# 사용
#   export ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx ASC_KEY_PATH=~/keys/AuthKey_XXXXXXXXXX.p8
#   scripts/upload_appstore.sh build      # build/Albumate.xcarchive를 서명해 업로드 (scripts/release_preflight.sh --archive 먼저)
#   scripts/upload_appstore.sh metadata   # fastlane/metadata, fastlane/screenshots 업로드 (뒤에 fastlane 옵션을 붙일 수 있다. 예: --skip_screenshots true)
#   scripts/upload_appstore.sh all
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
: "${ASC_KEY_ID:?ASC_KEY_ID를 지정한다}"
: "${ASC_ISSUER_ID:?ASC_ISSUER_ID를 지정한다}"
: "${ASC_KEY_PATH:?ASC_KEY_PATH(.p8 파일 경로)를 지정한다}"
KEY_PATH=$(eval echo "$ASC_KEY_PATH")
[ -f "$KEY_PATH" ] || { echo "키 파일이 없다: $KEY_PATH" >&2; exit 1; }
WHAT=${1:-all}

upload_build() {
  local archive="$ROOT/build/Albumate.xcarchive"
  [ -d "$archive" ] || { echo "아카이브가 없다. scripts/release_preflight.sh --archive를 먼저 실행한다." >&2; exit 1; }
  # 배포용 인증서·프로비저닝 프로파일은 Xcode가 API 키로 자동 관리한다.
  xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$ROOT/release/ExportOptions.plist" \
    -exportPath "$ROOT/build/export" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$KEY_PATH" \
    -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  echo "빌드 업로드 요청 완료. App Store Connect › TestFlight에서 처리(10~30분)를 기다린다."
}

upload_metadata() {
  command -v fastlane >/dev/null || { echo "fastlane이 없다 (brew install fastlane)" >&2; exit 1; }
  python3 -I scripts/check_metadata.py fastlane/metadata --expect 35
  local json
  json=$(mktemp -t asc-key).json
  trap 'rm -f "$json"' RETURN
  python3 -I - "$ASC_KEY_ID" "$ASC_ISSUER_ID" "$KEY_PATH" > "$json" <<'PY'
import json, sys
key_id, issuer, path = sys.argv[1:4]
print(json.dumps({"key_id": key_id, "issuer_id": issuer, "key": open(path).read(), "in_house": False}))
PY
  fastlane deliver --api_key_path "$json" "$@"
}

case "$WHAT" in
  build) upload_build ;;
  metadata) shift; upload_metadata "$@" ;;
  all) upload_build; upload_metadata ;;
  *) echo "사용: $0 build|metadata|all" >&2; exit 1 ;;
esac
