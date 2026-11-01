#!/usr/bin/env python3
"""fastlane/metadata의 App Store 메타데이터를 검사한다.

- 언어 폴더마다 필수 파일이 있고 비어 있지 않은지
- 글자 수 제한: 이름·부제 30, 프로모션 170, 키워드 100, 설명 4000
- 키워드에 ", "(쉼표 뒤 공백)가 없는지, 이름·부제에 쓴 단어를 키워드에서 반복하지 않는지 (경고)
- 설명에 개인정보처리방침·이용약관 링크가 있는지 (구독 앱 필수)
- URL 파일이 모든 언어에서 같은지

사용: python3 -I scripts/check_metadata.py [fastlane/metadata] [--expect 35]
종료 코드 0 = 통과
"""
import argparse
import os
import re
import sys

LIMITS = {"name": 30, "subtitle": 30, "promotional_text": 170, "keywords": 100, "description": 4000}
REQUIRED = ["name", "subtitle", "promotional_text", "keywords", "description", "privacy_url", "support_url"]
NON_LOCALE = {"review_information", "trade_representative_contact_information"}


def read(folder, name):
    path = os.path.join(folder, f"{name}.txt")
    return open(path, encoding="utf-8").read().strip() if os.path.exists(path) else None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("root", nargs="?", default="fastlane/metadata")
    parser.add_argument("--expect", type=int, help="기대하는 언어 수")
    args = parser.parse_args()

    locales = sorted(d for d in os.listdir(args.root)
                     if os.path.isdir(os.path.join(args.root, d)) and d not in NON_LOCALE)
    errors, warnings = [], []
    urls = {}
    for locale in locales:
        folder = os.path.join(args.root, locale)
        values = {name: read(folder, name) for name in REQUIRED + ["marketing_url"]}
        for name in REQUIRED:
            if not values[name]:
                errors.append(f"{locale}: {name}.txt 없음 또는 비어 있음")
        for name, limit in LIMITS.items():
            if values.get(name) and len(values[name]) > limit:
                errors.append(f"{locale}: {name} {len(values[name])}자 > {limit}")
        keywords = values.get("keywords") or ""
        # 가이드라인 5.2.5: 이름·부제·키워드에 Apple 제품명을 쓰면 반려된다. (2026-10-30 심사에서 부제의 'iPhone'으로 반려)
        for name in ("name", "subtitle", "keywords"):
            found = re.findall(r"(?<![A-Za-z])(iPhone|iPad|iOS|Apple|Mac|iCloud)(?![A-Za-z])", values.get(name) or "", re.IGNORECASE)
            if found:
                errors.append(f"{locale}: {name}에 Apple 제품명 {sorted(set(found))} (가이드라인 5.2.5)")
        if ", " in keywords:
            errors.append(f"{locale}: keywords에 ', '가 있음 (공백도 글자 수에 들어간다)")
        title_words = {w.lower() for w in re.findall(r"\w+", f"{values.get('name') or ''} {values.get('subtitle') or ''}") if len(w) > 2}
        repeated = [k for k in keywords.split(",") if k.strip().lower() in title_words]
        if repeated:
            warnings.append(f"{locale}: 이름·부제와 겹치는 키워드 {repeated} (검색에는 이미 반영된다)")
        description = values.get("description") or ""
        for name in ("privacy_url",):
            if values.get(name) and values[name] not in description:
                errors.append(f"{locale}: 설명에 {name} 링크가 없음")
        if "apple.com/legal/internet-services/itunes/dev/stdeula" not in description:
            warnings.append(f"{locale}: 설명에 Apple 표준 이용약관(EULA) 링크가 없음 (구독이 있으면 넣는다)")
        for name in ("privacy_url", "support_url", "marketing_url"):
            if values.get(name):
                urls.setdefault(name, set()).add(values[name])
    for name, found in urls.items():
        if len(found) > 1:
            errors.append(f"{name}가 언어마다 다름: {sorted(found)}")
    if args.expect and len(locales) != args.expect:
        errors.append(f"언어 수 {len(locales)} ≠ 기대 {args.expect}")

    print(f"locales: {len(locales)}")
    for line in warnings:
        print(f"warning: {line}")
    for line in errors:
        print(f"error: {line}")
    print("OK" if not errors else f"{len(errors)} error(s)")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
