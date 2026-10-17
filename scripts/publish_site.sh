#!/usr/bin/env bash
# 공개 페이지를 스튜디오 GitHub Pages 저장소에 게시한다.
#   release/site/   → goyo-drive/goyo-drive.github.io 의 albumate/  (앱 소개·개인정보처리방침·지원)
#   release/studio/ → 저장소 맨 위 (스튜디오 소개, app-ads.txt 등 모든 앱이 함께 쓰는 파일)
# 다른 앱의 폴더는 건드리지 않는다. 바뀐 게 없으면 커밋하지 않는다.
#
#   scripts/publish_site.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO=goyo-drive/goyo-drive.github.io
APP_DIR=albumate
WORK="$ROOT/build/site-publish"
# 회사 SSH 키와 섞이지 않도록 gh 로그인(HTTPS)으로만 접근한다.
GIT=(git -c credential.helper= -c "credential.helper=!gh auth git-credential")

rm -rf "$WORK"
"${GIT[@]}" clone --quiet --depth 1 "https://github.com/$REPO.git" "$WORK"
mkdir -p "$WORK/$APP_DIR"
rsync -a --delete "$ROOT/release/site/" "$WORK/$APP_DIR/"
rsync -a "$ROOT/release/studio/" "$WORK/"
touch "$WORK/.nojekyll"

cd "$WORK"
LOGIN=$(gh api user --jq .login)
git config user.name "$LOGIN"
git config user.email "$(gh api user --jq .id)+$LOGIN@users.noreply.github.com"
git add -A
if git diff --cached --quiet; then
  echo "바뀐 내용이 없다"
  exit 0
fi
git commit --quiet -m "Update $APP_DIR pages"
"${GIT[@]}" push --quiet origin HEAD
echo "게시함 → https://${REPO#*/}/$APP_DIR/ (반영까지 1~2분)"
