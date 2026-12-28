#!/usr/bin/env python3
"""Offline subsetting script for AlibabaPuHuiTi-3 TTF fonts bundled in pdf_export_print.

Keeps 100% pure-local offline support while trimming ~16.1 MB full CJK fonts down to
~3.5-4.0 MB (~75% smaller):
- Full ASCII, Latin-1 Supplement, General Punctuation, Currency, Letterlike/Number Forms,
  Arrows, Math Operators, Enclosed Alphanumerics, Box Drawing, Geometric Shapes,
  CJK Symbols & Punctuation, Fullwidth Forms, engineering units & checkmarks.
- All 6,763 GB2312 Level-1 + Level-2 Chinese characters.
- Curated common modern Chinese surnames, engineering, construction & finance characters.
- Optional extra text files (--extra-file) so project-specific terminology is guaranteed.

Usage:
  python3 tool/subset_fonts.py --source-dir /path/to/full_fonts --output-dir assets/fonts
"""
import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

EXTRA_COMMON_CHARS = (
    # Common modern names, construction, engineering, finance & contract terms outside GB2312
    "镕喆淼晟祺璟睿萱宸梓皓昊煜炜烨鑫铭锐锦钰珺瑜琪瑶琳怡欣悦妍姝媛娴岚峯嵩巍峻岭峡峒峨峪峭"
    "祎翊轩泽宇航逸辰熙涵诺汐桐沫苒柠澄玥琦璇璐瑾瑛琬琛琼玑璨"
    "堃堉塇塈塉塌塍塋塏塐塑塒塓塔塕塖塗塘塙塚塛塜塝塞塟塠塡塢塣塤塥"
    "砼砌砖瓦砾硂砹砺砻础硁硃硄硅硆硇硈硉硊硋硌硍硎"
    "啰喽咯嗯哼呗喔噢呃嘛哒呐啦呀哇咦哟哎唉嗨嘿"
    "〇〡〢〣〤〥〦〧〨〩"
    "㎡㎥㎞㎜㎝㎏㎎㎖㎘㎾㎿㎐㎑㎒㎓"
    "✓✔✕✖✗✘☐☑☒★☆●○■□▲△◆◇"
)

UNICODE_RANGES = (
    (0x0020, 0x007E),  # ASCII
    (0x00A0, 0x00FF),  # Latin-1 Supplement
    (0x2000, 0x206F),  # General Punctuation
    (0x20A0, 0x20CF),  # Currency Symbols
    (0x2100, 0x218F),  # Letterlike & Number Forms
    (0x2190, 0x22FF),  # Arrows & Math Operators
    (0x2460, 0x24FF),  # Enclosed Alphanumerics
    (0x2500, 0x25FF),  # Box Drawing & Geometric Shapes
    (0x3000, 0x303F),  # CJK Symbols & Punctuation
    (0xFF00, 0xFFEF),  # Fullwidth Forms
)

FONT_FILES = (
    "AlibabaPuHuiTi-3-55-Regular.ttf",
    "AlibabaPuHuiTi-3-85-Bold.ttf",
)


def build_charset(extra_files: list[Path]) -> str:
    chars: set[str] = set()
    for start, end in UNICODE_RANGES:
        for cp in range(start, end + 1):
            chars.add(chr(cp))

    # Full GB2312 (6,763 Hanzi + fullwidth punctuation/symbols)
    for lead in range(0xA1, 0xF8):
        for trail in range(0xA1, 0xFF):
            try:
                chars.add(bytes([lead, trail]).decode("gb2312"))
            except UnicodeDecodeError:
                pass

    chars.update(EXTRA_COMMON_CHARS)

    for extra_path in extra_files:
        if extra_path.is_file():
            for ch in extra_path.read_text(encoding="utf-8", errors="ignore"):
                if ord(ch) >= 0x20:
                    chars.add(ch)

    return "".join(sorted(chars))


def main() -> int:
    parser = argparse.ArgumentParser(description="Subset bundled AlibabaPuHuiTi-3 fonts offline.")
    parser.add_argument("--source-dir", type=Path, default=Path("assets/fonts"))
    parser.add_argument("--output-dir", type=Path, default=Path("assets/fonts"))
    parser.add_argument("--extra-file", type=Path, action="append", default=[])
    args = parser.parse_args()

    charset = build_charset(args.extra_file)
    print(f"Charset size: {len(charset)} unique characters")

    args.output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".txt", delete=False) as tf:
        tf.write(charset)
        text_file = Path(tf.name)

    try:
        for font_name in FONT_FILES:
            src = args.source_dir / font_name
            dst = args.output_dir / font_name
            tmp_dst = dst.with_suffix(".subset.ttf")
            if not src.is_file():
                raise FileNotFoundError(f"Missing source font: {src}")
            before = src.stat().st_size
            subprocess.run(
                [
                    sys.executable,
                    "-m",
                    "fontTools.subset",
                    str(src),
                    f"--text-file={text_file}",
                    f"--output-file={tmp_dst}",
                    "--layout-features=*",
                    "--notdef-glyph",
                    "--notdef-outline",
                    "--recommended-glyphs",
                    "--name-IDs=*",
                    "--name-legacy",
                    "--name-languages=*",
                ],
                check=True,
            )
            tmp_dst.replace(dst)
            after = dst.stat().st_size
            print(
                f"  {font_name}: {before/1024/1024:.2f} MB -> {after/1024/1024:.2f} MB "
                f"(saved {(before - after)/1024/1024:.2f} MB)"
            )
    finally:
        text_file.unlink(missing_ok=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
