#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v38 配色对比度检查：与 scripts/verify-collection-contrast.py 相同的规则。
正文（text）>= 4.5:1，功能控件轨道（controlTrack = ink3）>= 3:1；line 仅装饰、只报告。"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from spec import THEMES, palette, PALETTE_KEYS


def lum(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def ratio(a, b):
    lo, hi = sorted((lum(a), lum(b)))
    return (hi + 0.05) / (lo + 0.05)


TEXT_PAIRS = [("ink", "bg"), ("ink2", "bg"), ("ink3", "bg"), ("accent", "bg"),
              ("ink", "surface"), ("ink2", "surface"), ("ink3", "surface"),
              ("ink3", "surface2"), ("accent", "surface"), ("onAccent", "accent"),
              ("ink", "accentSoft"), ("accent", "accentSoft")]
CTRL_PAIRS = [("ink3", "bg"), ("ink3", "surface"), ("ink3", "surface2")]


def main():
    fails = 0
    for t in THEMES:
        modes = ["dark"] if t["fixed"] else ["light", "dark"]
        for mode in modes:
            p = palette(t, mode)
            for fg, bg in TEXT_PAIRS:
                r = ratio(p[fg], p[bg])
                flag = "ok " if r >= 4.5 else "FAIL"
                if r < 4.5:
                    fails += 1
                print(f"{flag} {t['raw']}/{mode} text {fg:>9}/{bg:<9} {r:5.2f}  #{p[fg]} on #{p[bg]}")
            for fg, bg in CTRL_PAIRS:
                r = ratio(p[fg], p[bg])
                if r < 3:
                    fails += 1
                    print(f"FAIL {t['raw']}/{mode} ctrl {fg}/{bg} {r:.2f}")
            r = ratio(p["line"], p["bg"])
            print(f"info {t['raw']}/{mode} deco line/bg {r:.2f}")
    print(f"\n{'ALL PASS' if fails == 0 else f'{fails} FAILURES'}")
    return 1 if fails else 0


if __name__ == "__main__":
    raise SystemExit(main())
