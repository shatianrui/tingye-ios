#!/usr/bin/env python3
"""Check actual Swift UI and reader tokens (light/dark); run from any directory.

Functional control boundaries (controlTrack, derived from ink3) must reach 3:1.
Decorative `line` separators are reported for information only, not failed.
Handles both pair(light, dark) themes and fixed-color themes (night / soundField / seineNight).
"""
from pathlib import Path
import re

SOURCE = Path(__file__).resolve().parents[1] / "Tingye/Theme.swift"
THEMES = "terracotta moss press night paperEdit distantPeaks soundField swissGrid parisLove leftBankCafe seineNight provenceHoliday".split()
TEXT_PAIRS = [
    ("ink", "bg"), ("ink2", "bg"), ("ink3", "bg"), ("accent", "bg"),
    ("ink", "surface"), ("ink2", "surface"), ("ink3", "surface"),
    ("ink3", "surface2"), ("accent", "surface"), ("onAccent", "accent"),
    ("ink", "accentSoft"), ("accent", "accentSoft"),
]
# controlTrack == ink3 (see ThemePalette.init); these are the functional boundaries.
CONTROL_PAIRS = [("ink3", "bg"), ("ink3", "surface"), ("ink3", "surface2")]
DECORATIVE_PAIRS = [("line", "bg"), ("line", "surface"), ("line", "surface2")]


def luminance(value):
    channels = [int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return sum(weight * (c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
               for c, weight in zip(channels, (0.2126, 0.7152, 0.0722)))


def ratio(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)


def theme_colors(block):
    """key -> (light, dark). Fixed-color themes use the same value for both."""
    colors = {}
    for key, light, dark in re.findall(
            r"(\w+): pair\(0x([0-9A-Fa-f]{6}), 0x([0-9A-Fa-f]{6})\)", block):
        colors[key] = (light.upper(), dark.upper())
    for key, value in re.findall(
            r"(\w+): Color\(UIColor\(hex: 0x([0-9A-Fa-f]{6})\)\)", block):
        colors.setdefault(key, (value.upper(), value.upper()))
    return colors


def main():
    source = SOURCE.read_text(encoding="utf-8")
    text_results, control_results, decorative = {}, {}, {}
    for theme in THEMES:
        match = re.search(rf"private static let {theme} = Self\((.*?)\n\n", source, re.S)
        if not match:
            print(f"SKIP {theme}: palette block not found")
            continue
        ui = theme_colors(match.group(1))
        modes = ("light", "dark") if theme not in ("night", "soundField", "seineNight") else ("dark",)
        for i, mode in enumerate(modes):
            for fg, bg in TEXT_PAIRS:
                if fg in ui and bg in ui:
                    text_results[f"{theme}/{mode} UI {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            for fg, bg in CONTROL_PAIRS:
                if fg in ui and bg in ui:
                    control_results[f"{theme}/{mode} controlTrack {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            for fg, bg in DECORATIVE_PAIRS:
                if fg in ui and bg in ui:
                    decorative[f"{theme}/{mode} line {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
        paper = {key: re.findall(r"0x([0-9A-Fa-f]{6})", values) for key, values in re.findall(
            rf"case \(\.{theme}, (true|false|_)\): \(([^)]+)\)", source)}
        for mode_key, mode in (("false", "light"), ("true", "dark")):
            if mode_key in paper and len(paper[mode_key]) >= 5:
                bg, fg, secondary, highlight, accent = paper[mode_key][:5]
                for label, a, b in [("body", fg, bg), ("secondary", secondary, bg),
                                    ("highlighted text", fg, highlight), ("links", accent, bg)]:
                    text_results[f"{theme}/{mode} reader {label}"] = ratio(a, b)

    failures = 0
    for group, results, minimum in [("text", text_results, 4.5), ("control boundaries", control_results, 3)]:
        if not results:
            continue
        failed = {label: value for label, value in results.items() if value < minimum}
        for label, value in failed.items():
            print(f"FAIL {label}: {value:.2f}:1")
        print(f"{group}: {len(results) - len(failed)}/{len(results)} at least {minimum}:1; "
              f"minimum {min(results.values()):.2f}:1")
        failures += len(failed)
    if decorative:
        print(f"decorative line (informational, not required): "
              f"{min(decorative.values()):.2f}:1 .. {max(decorative.values()):.2f}:1")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
