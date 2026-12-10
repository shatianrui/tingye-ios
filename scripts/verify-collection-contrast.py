#!/usr/bin/env python3
"""Check actual Swift UI and reader tokens (light/dark); run from any directory."""
from pathlib import Path
import re

SOURCE = Path(__file__).resolve().parents[1] / "Tingye/Theme.swift"
COLLECTION = "sakura manga witch orbit glass film porcelain pixel".split()
TEXT_PAIRS = [
    ("ink", "bg"), ("ink2", "bg"), ("ink3", "bg"), ("accent", "bg"),
    ("ink", "surface"), ("ink2", "surface"), ("ink3", "surface"),
    ("ink3", "surface2"), ("accent", "surface"), ("onAccent", "accent"),
    ("ink", "accentSoft"), ("accent", "accentSoft"),
]

def luminance(value):
    channels = [int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return sum(weight * (c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
               for c, weight in zip(channels, (0.2126, 0.7152, 0.0722)))

def ratio(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)

def main():
    source = SOURCE.read_text()
    results = {}
    for theme in COLLECTION:
        block = re.search(rf"private static let {theme} = Self\((.*?)\n\n", source, re.S)[1]
        ui = {key: (light, dark) for key, light, dark in re.findall(
            r"(\w+): pair\(0x([0-9A-F]{6}), 0x([0-9A-F]{6})\)", block)}
        paper = {key: re.findall(r"0x([0-9A-F]{6})", values) for key, values in re.findall(
            rf"case \(\.{theme}, (true|false|_)\): \(([^)]+)\)", source)}
        for i, mode in enumerate(("false", "true")):
            for fg, bg in TEXT_PAIRS:
                results[f"{theme}/{mode} UI {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            bg, fg, secondary, highlight, accent = paper.get(mode) or paper["_"]
            for label, a, b in [("body", fg, bg), ("secondary", secondary, bg),
                                ("highlighted text", fg, highlight), ("links", accent, bg)]:
                results[f"{theme}/{mode} reader {label}"] = ratio(a, b)

    failure = {label: value for label, value in results.items() if value < 4.5}
    for label, value in failure.items():
        print(f"FAIL {label}: {value:.2f}:1")
    print(f"{len(results) - len(failure)}/{len(results)} pairs at least 4.5:1; minimum {min(results.values()):.2f}:1")
    return int(bool(failure))

if __name__ == "__main__":
    raise SystemExit(main())
