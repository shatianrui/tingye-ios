#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 Tingye/ 下的资源加入 Tingye app target 的 Resources phase 与 Resources group。
普通文件: python3 scripts/add-resources.py Resources/ecdict-mini.csv
目录引用(整个文件夹进 bundle): python3 scripts/add-resources.py folder:Resources/piper-zh-xiaoya
"""
import re
import secrets
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBX = ROOT / "Tingye.xcodeproj/project.pbxproj"
APP_RESOURCES_PHASE = "54D7B399EB660ECB54A0DD0C"  # Tingye app target 的 Resources phase


def resources_group_block(s):
    m = re.search(r'(\w{24}) /\* Resources \*/ = \{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = \(\n', s)
    assert m
    end = s.index('\t\t\t);', m.end())
    return m.group(1), m.end(), end


def phase_files_end(s):
    start = s.index(f'\t\t{APP_RESOURCES_PHASE} /* Resources */ = {{')
    return s.index('\t\t\t);', start)


def main():
    names = sys.argv[1:]
    s = PBX.read_text(encoding="utf-8")
    for name in names:
        is_folder = name.startswith("folder:")
        rel = name[7:] if is_folder else name
        full = ROOT / "Tingye" / rel
        assert full.exists(), rel
        disp = Path(rel).name
        if is_folder:
            if f'lastKnownFileType = folder; path = "{disp}";' in s:
                print("already present:", rel); continue
        elif f'path = "{disp}"; sourceTree = "<group>";' in s:
            print("already present:", rel); continue
        fid, bid = secrets.token_hex(12).upper(), secrets.token_hex(12).upper()
        if is_folder:
            ref = (f'\t\t{fid} /* {disp} */ = {{isa = PBXFileReference; lastKnownFileType = folder; '
                   f'path = "{disp}"; sourceTree = "<group>"; }};\n')
        else:
            ext = full.suffix
            ftype = {".csv": "text", ".txt": "text", ".zip": "archive.zip"}.get(ext, "file")
            ref = (f'\t\t{fid} /* {disp} */ = {{isa = PBXFileReference; includeInIndex = 1; lastKnownFileType = {ftype}; '
                   f'path = "{disp}"; sourceTree = "<group>"; }};\n')
        s = s.replace("/* End PBXFileReference section */", ref + "/* End PBXFileReference section */", 1)
        bf = f'\t\t{bid} /* {disp} in Resources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {disp} */; }};\n'
        s = s.replace("/* End PBXBuildFile section */", bf + "/* End PBXBuildFile section */", 1)
        _, gstart, gend = resources_group_block(s)
        s = s[:gend] + f'\t\t\t\t{fid} /* {disp} */,\n' + s[gend:]
        pend = phase_files_end(s)
        s = s[:pend] + f'\t\t\t\t{bid} /* {disp} in Resources */,\n' + s[pend:]
        print("added resource:", rel)
    PBX.write_text(s, encoding="utf-8")


if __name__ == "__main__":
    main()
