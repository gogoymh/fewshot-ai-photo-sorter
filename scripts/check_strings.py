#!/usr/bin/env python3
"""Xcode 문자열 카탈로그(.xcstrings)에서 번역이 빠진 문자열을 찾는다.

사용: python3 -I scripts/check_strings.py Fewshot/Localizable.xcstrings Fewshot/InfoPlist.xcstrings
기준 언어 목록은 카탈로그에서 가장 많이 쓰인 언어 집합으로 잡는다. 종료 코드 0 = 빠진 것 없음.
"""
import collections
import json
import sys


def languages(entry):
    return set(entry.get("localizations", {}).keys())


def main():
    failed = False
    for path in sys.argv[1:]:
        strings = json.load(open(path, encoding="utf-8"))["strings"]
        counts = collections.Counter(lang for entry in strings.values() for lang in languages(entry))
        expected = {lang for lang, count in counts.items() if count >= max(counts.values()) * 0.5}
        missing = []
        for key, entry in strings.items():
            if entry.get("shouldTranslate") is False or entry.get("extractionState") == "stale" or not key.strip():
                continue
            gaps = sorted(expected - languages(entry))
            states = {lang: (loc.get("stringUnit") or {}).get("state") for lang, loc in entry.get("localizations", {}).items()}
            needs_review = sorted(lang for lang, state in states.items() if state not in (None, "translated"))
            if gaps or needs_review:
                missing.append((key, gaps, needs_review))
        print(f"{path}: {len(strings)} strings, {len(expected)} languages, {len(missing)} incomplete")
        for key, gaps, review in missing[:30]:
            print(f"  - {key[:70]!r}: missing {gaps[:6]}{'…' if len(gaps) > 6 else ''} {('review ' + str(review)) if review else ''}")
        failed |= bool(missing)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
