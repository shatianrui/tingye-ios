#!/usr/bin/env python3
"""Check all 16 production themes' contrast, reader colors, and bundled resources.

Functional control boundaries (controlTrack, derived from ink3) must reach 3:1.
Decorative `line` separators are reported for information only, not failed.
Handles both pair(light, dark) themes and fixed-color themes.
"""
import json
from pathlib import Path
import re
import struct

APP = Path(__file__).resolve().parents[1] / "Tingye"
ASSETS = APP / "Resources/Assets.xcassets"
THEMES = ("terracotta moss press night paperEdit distantPeaks swissGrid soundField "
          "parisLove leftBankCafe seineNight provenceHoliday mangaShonen mangaShojo mangaNoir mangaPop").split()
FIXED = {"night", "soundField", "seineNight", "mangaNoir"}
TOKENS = set("bg surface surface2 surfaceSunken ink ink2 ink3 line accent accentSoft onAccent".split())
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


def validate_resources(source):
    catalog = json.loads((APP / "Resources/Localizable.xcstrings").read_text())["strings"]
    for property_name in ("directionTitle", "collectionDescription"):
        block = source.split(f"var {property_name}: String {{", 1)[1].split("\n        }", 1)[0]
        entries = dict(re.findall(r'case \.(\w+): "([^"]+)"', block))
        if set(entries) != set(THEMES):
            raise ValueError(f"{property_name}: missing or unexpected themes")
        for key in entries.values():
            units = catalog[key]["localizations"]
            for language in ("en", "ja", "zh-Hans", "zh-Hant"):
                if not units[language]["stringUnit"]["value"]:
                    raise ValueError(f"{key}: no {language} translation")

    icons = dict(re.findall(r'case \.(\w+): "(AppIcon-[^"]+)"', (APP / "TingyeApp.swift").read_text()))
    if set(icons) != set(THEMES[4:]) or len(set(icons.values())) != len(icons):
        raise ValueError("Expected 12 unique alternate icons; essentials must use the primary icon")
    for theme in THEMES:
        image_set = ASSETS / f"Edition-{theme}.imageset"
        image = json.loads((image_set / "Contents.json").read_text())["images"][0]
        if not (image_set / image["filename"]).is_file():
            raise ValueError(f"{theme}: illustration missing")
    for icon in icons.values():
        icon_set = ASSETS / f"{icon}.appiconset"
        image = json.loads((icon_set / "Contents.json").read_text())["images"][0]
        png = (icon_set / image["filename"]).read_bytes()
        if png[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">IIBB", png[16:26]) != (1024, 1024, 8, 2):
            raise ValueError(f"{icon}: expected a 1024×1024 opaque RGB PNG")
    print("Resource coverage: 16 illustrations, 32 localized strings, 12 alternate icons")


def main():
    source = (APP / "Theme.swift").read_text(encoding="utf-8")
    validate_resources(source)
    text_results, control_results, decorative = {}, {}, {}
    for theme in THEMES:
        match = re.search(rf"private static let {theme} = Self\((.*?)\n\n", source, re.S)
        if not match:
            raise ValueError(f"{theme}: palette block not found")
        block = match.group(1)
        ui = theme_colors(block)
        if ui.keys() != TOKENS or ("alwaysDark: true" in block) != (theme in FIXED):
            raise ValueError(f"{theme}: missing tokens or unexpected fixed-dark status")
        modes = ((1, "dark", "_"),) if theme in FIXED else ((0, "light", "false"), (1, "dark", "true"))
        paper = {key: re.findall(r"0x([0-9A-Fa-f]{6})", values) for key, values in re.findall(
            rf"case \(\.{theme}, (true|false|_)\): \(([^)]+)\)", source)}
        if paper.keys() != {mode_key for _, _, mode_key in modes}:
            raise ValueError(f"{theme}: reader paper modes do not match UI")
        for i, mode, mode_key in modes:
            for fg, bg in TEXT_PAIRS:
                text_results[f"{theme}/{mode} UI {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            for fg, bg in CONTROL_PAIRS:
                control_results[f"{theme}/{mode} controlTrack {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            for fg, bg in DECORATIVE_PAIRS:
                decorative[f"{theme}/{mode} line {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            if paper[mode_key] != [ui[token][i] for token in ("bg", "ink", "ink2", "accentSoft", "accent")]:
                raise ValueError(f"{theme}/{mode}: reader paper colors do not match UI")
            bg, fg, secondary, highlight, accent = paper[mode_key]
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
