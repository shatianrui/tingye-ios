#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""向 Tingye.xcodeproj 添加 SPM 包依赖（模仿现有 Pow 条目），产品挂到 Tingye 与 TingyeTests 两个 target。

用法:
  python3 scripts/add-spm-package.py <repoURL> <productName> <version> [version|branch|revision]
  python3 scripts/add-spm-package.py local:<相对路径> <productName> -

例:
  python3 scripts/add-spm-package.py https://github.com/Cocoanetics/DTCoreText.git DTCoreText 1.6.28 version
  python3 scripts/add-spm-package.py local:Vendor/SherpaOnnx SherpaOnnx -
"""
import re
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBX = ROOT / "Tingye.xcodeproj/project.pbxproj"

APP_FRAMEWORKS = "1B0B5866ED010573055D58CF"   # Tingye Frameworks phase
TEST_FRAMEWORKS = "9B817AFBDD50537996B3D769"    # TingyeTests Frameworks phase


def hexid():
    return uuid.uuid4().hex[:24].upper()


def main():
    repo, product, version = sys.argv[1], sys.argv[2], sys.argv[3]
    kind = sys.argv[4] if len(sys.argv) > 4 else "version"
    text = PBX.read_text(encoding="utf-8")
    ref, dep, build_app, build_test = hexid(), hexid(), hexid(), hexid()
    local = repo.startswith("local:")

    # 1) 包引用条目
    if local:
        rel = repo[6:]
        entry = (f'\t\t{ref} /* XCLocalSwiftPackageReference "{product}" */ = {{\n'
                 f'\t\t\tisa = XCLocalSwiftPackageReference;\n'
                 f'\t\t\trelativePath = "{rel}";\n'
                 f'\t\t}};\n')
        begin = "/* Begin XCLocalSwiftPackageReference section */"
        if begin not in text:
            remote_begin = "/* Begin XCRemoteSwiftPackageReference section */"
            text = text.replace(remote_begin,
                                "/* Begin XCLocalSwiftPackageReference section */\n"
                                "/* End XCLocalSwiftPackageReference section */\n\n" + remote_begin, 1)
        anchor = "/* End XCLocalSwiftPackageReference section */"
        text = text.replace(anchor, entry + anchor, 1)
        ref_comment = f'XCLocalSwiftPackageReference "{product}"'
    else:
        if kind == "version":
            req = f'\t\t\t\tkind = upToNextMajorVersion;\n\t\t\t\tminimumVersion = {version};\n'
        elif kind == "branch":
            req = f'\t\t\t\tkind = branch;\n\t\t\t\tbranch = {version};\n'
        else:
            req = f'\t\t\t\tkind = revision;\n\t\t\t\trevision = {version};\n'
        entry = (f'\t\t{ref} /* XCRemoteSwiftPackageReference "{product}" */ = {{\n'
                 f'\t\t\tisa = XCRemoteSwiftPackageReference;\n'
                 f'\t\t\trepositoryURL = "{repo}";\n'
                 f'\t\t\trequirement = {{\n{req}\t\t\t}};\n'
                 f'\t\t}};\n')
        anchor = "/* End XCRemoteSwiftPackageReference section */"
        assert anchor in text
        text = text.replace(anchor, entry + anchor, 1)
        ref_comment = f'XCRemoteSwiftPackageReference "{product}"'

    # 2) PBXProject.packageReferences
    anchor = '\t\t\t\t0F1E2D3C4B5A69788796A503 /* XCRemoteSwiftPackageReference "Pow" */,\n'
    assert anchor in text
    text = text.replace(anchor, anchor + f'\t\t\t\t{ref} /* {ref_comment} */,\n', 1)

    # 3) XCSwiftPackageProductDependency 条目
    entry = (f'\t\t{dep} /* {product} */ = {{\n'
             f'\t\t\tisa = XCSwiftPackageProductDependency;\n'
             f'\t\t\tpackage = {ref} /* {ref_comment} */;\n'
             f'\t\t\tproductName = {product};\n'
             f'\t\t}};\n')
    anchor = "/* End XCSwiftPackageProductDependency section */"
    assert anchor in text
    text = text.replace(anchor, entry + anchor, 1)

    # 4) 两个 target 的 packageProductDependencies（Pow 在 app target，ReadiumShared 在 tests target）
    anchor = '\t\t\t\t0F1E2D3C4B5A69788796A502 /* Pow */,\n'
    assert text.count(anchor) == 1
    text = text.replace(anchor, anchor + f'\t\t\t\t{dep} /* {product} */,\n', 1)
    anchor = '\t\t\t\t7F2766429B7B9CC3B70F43A2 /* ReadiumShared */,\n'
    assert text.count(anchor) == 1
    text = text.replace(anchor, anchor + f'\t\t\t\t{dep} /* {product} */,\n', 1)

    # 5) PBXBuildFile 条目（每个 target 一条）
    entry = (f'\t\t{build_app} /* {product} in Frameworks */ = {{isa = PBXBuildFile; productRef = {dep} /* {product} */; }};\n'
             f'\t\t{build_test} /* {product} in Frameworks */ = {{isa = PBXBuildFile; productRef = {dep} /* {product} */; }};\n')
    anchor = "/* End PBXBuildFile section */"
    assert anchor in text
    text = text.replace(anchor, entry + anchor, 1)

    # 6) 两个 Frameworks phase 的 files
    for phase, build in ((APP_FRAMEWORKS, build_app), (TEST_FRAMEWORKS, build_test)):
        block = re.search(rf'\t\t{phase} /\* Frameworks \*/ = \{{\n(?:.*\n)*?\t\t\}};', text)
        assert block, phase
        seg = block.group(0)
        assert f'{build} /* {product} in Frameworks */' not in seg
        anchor = '\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;'
        assert seg.count(anchor) == 1, seg[:200]
        new_seg = seg.replace(anchor, f'\t\t\t\t{build} /* {product} in Frameworks */,\n{anchor}', 1)
        text = text.replace(seg, new_seg, 1)

    PBX.write_text(text, encoding="utf-8")
    print(f"added {product} ({'local:' if local else ''}{repo}) ref={ref} dep={dep}")


if __name__ == "__main__":
    main()
