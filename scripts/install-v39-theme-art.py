#!/usr/bin/env python3
"""Install v39 edition art and alternate icons using librsvg's rsvg-convert."""

import argparse
import json
import re
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "Design/v39-all-new-themes/art"
ASSETS = ROOT / "Tingye/Resources/Assets.xcassets"
SVG = "http://www.w3.org/2000/svg"
SIZE = 1024


def rasterize(renderer, svg, size, background=None):
    args = [renderer, "--width", str(size), "--height", str(size)]
    if background:
        args += ["--background-color", background]
    return subprocess.run(args, input=svg, check=True, stdout=subprocess.PIPE).stdout


def install(name, data, icon):
    catalog = ASSETS / name
    catalog.mkdir(exist_ok=True)
    if not icon:
        image = {"filename": next(iter(data)), "idiom": "universal"}
        manifest = catalog / "Contents.json"
        if not manifest.exists() or json.loads(manifest.read_text())["images"] != [image]:
            manifest.write_text(json.dumps({
                "images": [image], "info": {"author": "xcode", "version": 1}
            }, indent=2) + "\n")
        for stale in ("art.svg", "art.png"):
            if stale not in data:
                (catalog / stale).unlink(missing_ok=True)
    for filename, body in data.items():
        (catalog / filename).write_bytes(body)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--renderer", default="rsvg-convert")
    args = parser.parse_args()
    app = (ROOT / "Tingye/TingyeApp.swift").read_text()
    alternates = dict(re.findall(r'case \.(\w+): "(AppIcon-[^"]+)"', app))
    essential = {"terracotta", "moss", "press", "night"}
    expected = essential | alternates.keys()
    if {path.stem.removeprefix("Edition-") for path in ART.glob("Edition-*.svg")} != expected:
        parser.error("v39 artwork must cover all four essentials and every alternate icon")

    ET.register_namespace("", SVG)
    text_tag = f"{{{SVG}}}text"
    clip_tag = f"{{{SVG}}}clipPath"
    for raw in sorted(expected):
        source = (ART / f"Edition-{raw}.svg").read_bytes()
        tree = ET.fromstring(source)
        # Bake lettering and clipping, which asset catalogs' SVG subset may not preserve.
        if any(node.tag in {text_tag, clip_tag} for node in tree.iter()):
            art = {"art.png": rasterize(args.renderer, source, 622)}
        else:
            art = {"art.svg": source}
        install(f"Edition-{raw}.imageset", art, icon=False)

        if raw not in alternates:
            continue  # The existing primary mark is shared by the four essentials.
        # Compose an opaque, full-bleed icon with safe margins and no lettering.
        background = tree[0].attrib["fill"]
        for parent in tree.iter():
            for node in list(parent):
                if node.tag == text_tag:
                    parent.remove(node)
        tree.attrib.update(x="64", y="64", width="896", height="896")
        wrapper = ET.Element(f"{{{SVG}}}svg", viewBox="0 0 1024 1024", width="1024", height="1024")
        wrapper.append(tree)
        png = rasterize(args.renderer, ET.tostring(wrapper), SIZE, background)
        if png[24:26] != b"\x08\x02":
            raise ValueError(f"{raw}: expected opaque 8-bit RGB output")
        name = alternates[raw]
        install(f"{name}.appiconset", {f"{name}.png": png}, icon=True)


if __name__ == "__main__":
    main()
