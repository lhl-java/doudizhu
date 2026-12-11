#!/usr/bin/env python3
"""
Reproducible UI font subsetter for 《道友请出牌》 (WebGL / Mini-Game first-package slimming).

Collects every character referenced across:
  - Printable ASCII (U+0020..U+007E) & card/UI punctuation symbols
  - art/assets/game/font-characters.txt
  - art/runtime/*.json
  - client/Assets/Scripts/**/*.cs
  - server-ddz/**/*.go

Usage:
  python scripts/subset_ui_font.py --dry-run
  python scripts/subset_ui_font.py --apply
"""
import argparse
import glob
import io
import os
import sys
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_PATH = os.path.join(REPO_ROOT, "client", "Assets", "Resources", "Ddz", "Fonts", "NotoSansCJK.ttf")

EXTRA_SYMBOLS = (
    "，。！？；：、“”‘’（）【】《》〈〉—…·•×÷±￥¥"
    "♠♥♣♦★☆✓✗✔✘→←↑↓▲▼◆◇●○■□①②③④⑤⑥⑦⑧⑨⑩"
    "道友请出牌仙门青云玉清紫霄天劫福禄寿喜财招纳旺顺吉安康乐"
    "小大明月星风云山海天生龙凤白黑红绿金木水火土玉仙剑客君子心梦雪花秋夏冬春南北东西中前后左右上下一二三四五六七八九十百千万亿好爱美开心欢快神魔圣王皇帝侠影流光清静真玄灵紫青蓝"
    "李王张刘陈杨赵黄周吴徐孙胡朱高林何郭马罗梁宋郑谢韩唐冯于董萧程曹袁邓许傅沈曾彭吕苏卢蒋蔡贾丁魏薛叶阎余潘杜戴夏钟汪田任姜范方石姚谭廖邹熊金陆郝孔白崔康毛邱秦江史顾侯邵孟龙万段钱汤尹黎易常武乔贺赖龚文"
)


def collect_project_chars() -> set[str]:
    chars: set[str] = {chr(cp) for cp in range(0x20, 0x7F)}
    chars.update(EXTRA_SYMBOLS)
    patterns = [
        os.path.join(REPO_ROOT, "art", "assets", "game", "font-characters.txt"),
        os.path.join(REPO_ROOT, "art", "runtime", "*.json"),
        os.path.join(REPO_ROOT, "client", "Assets", "Scripts", "**", "*.cs"),
        os.path.join(REPO_ROOT, "server-ddz", "**", "*.go"),
    ]
    for pat in patterns:
        for path in glob.glob(pat, recursive=True):
            try:
                with open(path, "r", encoding="utf-8", errors="ignore") as f:
                    chars.update(f.read())
            except OSError:
                pass
    return chars


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=FONT_PATH, help="Source TTF/OTF path")
    parser.add_argument("--output", default=FONT_PATH, help="Output TTF path")
    parser.add_argument("--apply", action="store_true", help="Write subsetted font to --output")
    parser.add_argument("--dry-run", action="store_true", help="Report metrics without writing")
    args = parser.parse_args()

    if not os.path.isfile(args.source):
        print(f"ERROR: source font not found: {args.source}", file=sys.stderr)
        return 1

    orig_size = os.path.getsize(args.source)
    font = TTFont(args.source)
    cmap = font.getBestCmap() or {}
    chars = collect_project_chars()
    unicodes = sorted(ord(c) for c in chars if ord(c) in cmap)
    missing_cjk = sorted(c for c in chars if 0x4E00 <= ord(c) <= 0x9FFF and ord(c) not in cmap)

    # Subset options tailored for Unity FreeType dynamic UGUI Font (keeps metrics & kerning, drops unused hinting/layout bloat)
    opts = Options()
    opts.hinting = False
    opts.desubroutinize = False
    opts.layout_features = []
    opts.name_IDs = [1, 2, 4, 6]
    opts.notdef_outline = True
    opts.drop_tables += ["DSIG", "GPOS", "GSUB", "GDEF", "vhea", "vmtx", "VORG"]

    subsetter = Subsetter(options=opts)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)

    buf = io.BytesIO()
    font.save(buf)
    new_bytes = buf.getvalue()
    new_size = len(new_bytes)

    print(f"Source: {os.path.relpath(args.source, REPO_ROOT)}")
    print(f"Original size: {orig_size:,} bytes ({orig_size / 1024:.1f} KiB) | cmap codepoints: {len(cmap)}")
    print(f"Subset size:   {new_size:,} bytes ({new_size / 1024:.1f} KiB) | retained codepoints: {len(unicodes)}")
    print(f"Savings:       {orig_size - new_size:,} bytes ({(1 - new_size / orig_size) * 100:.1f}%)")
    print(f"Missing CJK (not in source): {len(missing_cjk)} -> {''.join(missing_cjk[:30])}")

    if args.apply and not args.dry_run:
        with open(args.output, "wb") as out:
            out.write(new_bytes)
        print(f"Wrote subsetted font -> {os.path.relpath(args.output, REPO_ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
