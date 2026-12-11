#!/usr/bin/env python3
"""Check actual Swift UI and reader tokens (light/dark); run from any directory."""
from pathlib import Path
import re

SOURCE = Path(__file__).resolve().parents[1] / "Tingye/Theme.swift"
COLLECTION = "letterpress beeswaxRoom cyanotype grapeGallery pineWorkshop terracottaSteps mintGallery deepSpaceRadio".split()
TEXT_PAIRS = [
    ("ink", "bg"), ("ink2", "bg"), ("ink3", "bg"), ("accent", "bg"),
    ("ink", "surface"), ("ink2", "surface"), ("ink3", "surface"),
    ("ink3", "surface2"), ("accent", "surface"), ("onAccent", "accent"),
    ("ink", "accentSoft"), ("accent", "accentSoft"),
]
CONTROL_PAIRS = [("line", "bg"), ("line", "surface"), ("line", "surface2")]

def luminance(value):
    channels = [int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return sum(weight * (c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
               for c, weight in zip(channels, (0.2126, 0.7152, 0.0722)))

def ratio(a, b):
    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)

def main():
    source = SOURCE.read_text(encoding="utf-8")
    text_results = {}
    control_results = {}
    for theme in COLLECTION:
        block = re.search(rf"private static let {theme} = Self\((.*?)\n\n", source, re.S)[1]
        ui = {key: (light, dark) for key, light, dark in re.findall(
            r"(\w+): pair\(0x([0-9A-F]{6}), 0x([0-9A-F]{6})\)", block)}
        paper = {key: re.findall(r"0x([0-9A-F]{6})", values) for key, values in re.findall(
            rf"case \(\.{theme}, (true|false|_)\): \(([^)]+)\)", source)}
        for i, mode in enumerate(("light", "dark")):
            for fg, bg in TEXT_PAIRS:
                text_results[f"{theme}/{mode} UI {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            for fg, bg in CONTROL_PAIRS:
                control_results[f"{theme}/{mode} UI {fg}/{bg}"] = ratio(ui[fg][i], ui[bg][i])
            bg, fg, secondary, highlight, accent = paper["true" if mode == "dark" else "false"]
            for label, a, b in [("body", fg, bg), ("secondary", secondary, bg),
                                ("highlighted text", fg, highlight), ("links", accent, bg)]:
                text_results[f"{theme}/{mode} reader {label}"] = ratio(a, b)

    failures = 0
    for group, results, minimum in [("text", text_results, 4.5), ("control boundaries", control_results, 3)]:
        failed = {label: value for label, value in results.items() if value < minimum}
        for label, value in failed.items():
            print(f"FAIL {label}: {value:.2f}:1")
        print(f"{group}: {len(results) - len(failed)}/{len(results)} at least {minimum}:1; "
              f"minimum {min(results.values()):.2f}:1")
        failures += len(failed)
    return int(bool(failures))

if __name__ == "__main__":
    raise SystemExit(main())
