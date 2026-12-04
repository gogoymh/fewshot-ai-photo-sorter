#!/usr/bin/env python3
"""App Store 스크린샷용 사진을 Openverse에서 받는다 (CC0·퍼블릭 도메인만, 출처 표시 의무 없음).

검색 결과에는 스크린샷에 맞지 않는 사진(옛 기록 사진, 그림, 의료 사진 등)이 섞이므로 두 단계로 나눈다.

1) candidates: 클래스마다 후보를 받아 번호를 붙인 미리보기 시트(sheet.jpg)를 만든다.
   python3 -I scripts/fetch_screenshot_photos.py candidates OUT_DIR food "food|breakfast|dessert" --count 30

2) 사람이나 에이전트가 sheet.jpg를 보고 쓸 번호를 고른 뒤 assemble로 최종 세트를 만든다.
   python3 -I scripts/fetch_screenshot_photos.py assemble OUT_DIR food=3,5,8 pets=1,2,9 scenery=4,6,7

   클래스 순서(food, pets, scenery)대로 최신순 "food, pets, scenery, food, ..."가 되도록 촬영 날짜(EXIF)를 다시 쓴다.
   UI 테스트(FEWSHOT_UI_CLASSES)가 칩을 같은 순서로 돌아가며 누르기 때문이다.

출력: OUT_DIR/final/NN.jpg (01이 가장 최신), OUT_DIR/final/credits.json
"""
import argparse
import datetime as dt
import io
import json
import os
import sys
import urllib.parse
import urllib.request

from PIL import Image, ImageDraw, ImageFont, ImageOps

API = "https://api.openverse.org/v1/images/"
USER_AGENT = "fewshot-screenshots/1.0 (App Store screenshot preparation)"
MIN_SIDE = 680
SOURCES = ["flickr", "wikimedia"]


def search(term, source, pages=2):
    """익명 요청은 한 페이지에 20장까지다."""
    results = []
    for page in range(1, pages + 1):
        params = urllib.parse.urlencode({
            "q": term, "license": "cc0,pdm", "source": source,
            "page_size": 20, "page": page, "mature": "false",
        })
        request = urllib.request.Request(f"{API}?{params}", headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(request, timeout=30) as response:
            batch = json.load(response)["results"]
        results.extend(batch)
        if len(batch) < 20:
            break
    return results


def download(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def candidates(args):
    folder = os.path.join(args.out_dir, "candidates", args.name)
    os.makedirs(folder, exist_ok=True)
    seen, metas, thumbs = set(), [], []
    for term in args.query.split("|"):
        for source in SOURCES:
            if len(metas) >= args.count:
                break
            for result in search(term.strip(), source):
                if len(metas) >= args.count:
                    break
                if result["url"] in seen or min(result.get("width") or 0, result.get("height") or 0) < MIN_SIDE:
                    continue
                seen.add(result["url"])
                try:
                    image = ImageOps.exif_transpose(Image.open(io.BytesIO(download(result["url"])))).convert("RGB")
                except Exception as error:
                    print(f"  skip {result['url']}: {error}", file=sys.stderr)
                    continue
                if min(image.size) < MIN_SIDE:
                    continue
                image.thumbnail((2400, 2400))
                number = len(metas) + 1
                image.save(os.path.join(folder, f"{number:02d}.jpg"), "JPEG", quality=92)
                metas.append({"number": number, "title": result.get("title"), "creator": result.get("creator"),
                              "license": result.get("license"), "license_url": result.get("license_url"),
                              "source": result.get("foreign_landing_url")})
                thumb = image.copy()
                thumb.thumbnail((300, 300))
                thumbs.append((number, thumb))
    with open(os.path.join(folder, "meta.json"), "w") as file:
        json.dump(metas, file, ensure_ascii=False, indent=2)
    write_sheet(thumbs, os.path.join(folder, "sheet.jpg"))
    print(f"{args.name}: {len(metas)} candidates -> {folder}/sheet.jpg")


def write_sheet(thumbs, path, columns=6, cell=300):
    rows = (len(thumbs) + columns - 1) // columns
    sheet = Image.new("RGB", (columns * cell, max(rows, 1) * cell), "white")
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 44)
    except OSError:
        font = ImageFont.load_default()
    for index, (number, thumb) in enumerate(thumbs):
        x, y = (index % columns) * cell, (index // columns) * cell
        sheet.paste(thumb, (x + (cell - thumb.width) // 2, y + (cell - thumb.height) // 2))
        draw.rectangle([x, y, x + 64, y + 54], fill="black")
        draw.text((x + 8, y + 4), str(number), fill="white", font=font)
    sheet.save(path, "JPEG", quality=85)


def assemble(args):
    picks = []
    for item in args.picks:
        name, numbers = item.split("=")
        picks.append((name, [int(n) for n in numbers.split(",")]))
    rounds = min(len(numbers) for _, numbers in picks)
    final = os.path.join(args.out_dir, "final")
    os.makedirs(final, exist_ok=True)
    newest = dt.datetime(2026, 10, 10, 18, 0, 0)
    credits, order = [], 0
    for round_index in range(rounds):
        for name, numbers in picks:
            folder = os.path.join(args.out_dir, "candidates", name)
            metas = {m["number"]: m for m in json.load(open(os.path.join(folder, "meta.json")))}
            number = numbers[round_index]
            image = Image.open(os.path.join(folder, f"{number:02d}.jpg"))
            order += 1
            # 원본 EXIF는 버리고 촬영 날짜만 1시간씩 과거로 기록한다.
            stamp = (newest - dt.timedelta(hours=order - 1)).strftime("%Y:%m:%d %H:%M:%S")
            exif = Image.Exif()
            exif[0x0132] = stamp
            exif.get_ifd(0x8769)[0x9003] = stamp
            exif.get_ifd(0x8769)[0x9004] = stamp
            filename = f"{order:02d}.jpg"
            image.save(os.path.join(final, filename), "JPEG", quality=90, exif=exif.tobytes())
            credits.append({"file": filename, "class": name, **metas[number]})
    with open(os.path.join(final, "credits.json"), "w") as file:
        json.dump(credits, file, ensure_ascii=False, indent=2)
    print(f"saved {order} photos to {final}")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    c = sub.add_parser("candidates")
    c.add_argument("out_dir")
    c.add_argument("name")
    c.add_argument("query", help='검색어. "food|breakfast"처럼 |로 여러 개')
    c.add_argument("--count", type=int, default=30)
    a = sub.add_parser("assemble")
    a.add_argument("out_dir")
    a.add_argument("picks", nargs="+", help="클래스 순서대로 name=번호,번호,...")
    args = parser.parse_args()
    candidates(args) if args.command == "candidates" else assemble(args)


if __name__ == "__main__":
    main()
