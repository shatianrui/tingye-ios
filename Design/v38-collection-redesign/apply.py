#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 v38 重设计落地到 App 代码（由 spec.py 驱动，逐处替换，可重复核对）。

改动范围：
  Tingye/Theme.swift                    —— 12 套 ThemePalette、ReaderPaper.resolve、文案、贴纸色、plate、EditionBloom 主色
  TingyeTests/NativeCoreTests.swift      —— 期望 bg/accent
  TingyeTests/ReadiumPreferencesTests.swift —— 期望纸面色
  Tingye/Resources/Localizable.xcstrings —— 12 条主题描述的新 key + en/ja/zh-Hant 译文
  Tingye/Resources/Assets.xcassets/Edition-*.imageset/art.svg —— 新插画
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from spec import THEMES, palette

BY_RAW = {t["raw"]: t for t in THEMES}

# ---------------------------------------------------------------- 文案
OLD_DESC = {
    "paperEdit": "波尔多酒红 · 象牙信纸",
    "distantPeaks": "古董金描边 · 奶油纸面",
    "soundField": "烛金午夜 · 深紫黑纸",
    "swissGrid": "塞纳河蓝 · 副刊版式",
    "parisLove": "玫瑰粉 × 鸢尾紫 · 情书贴纸",
    "leftBankCafe": "开心果绿 × 焦糖橙 · 咖啡漫画",
    "seineNight": "月光金 × 星海蓝 · 强制深色",
    "provenceHoliday": "薰衣草紫 × 向日葵黄 · 假日明信片",
    "mangaShonen": "朱砂网点 · 放射分格",
    "mangaShojo": "樱粉星光 · 圆角对话框",
    "mangaNoir": "黑夜黄线 · 强制深色",
    "mangaPop": "黄蓝撞色 · 直角涂鸦",
}
NEW_DESC = {t["raw"]: t["desc"] for t in THEMES}

TRANSLATIONS = {
    "赤褐酒红 · 火漆玫瑰 · 象牙信笺": ("Oxblood · Wax-Seal Rose · Ivory Stationery",
        "オックスブラッド · 蝋封の薔薇 · アイボリー便箋", "赤褐酒紅 · 火漆玫瑰 · 象牙信箋"),
    "古董描金 · 鸢尾钥匙 · 奶油宫纸": ("Antique Gilding · Iris Key · Cream Palace Paper",
        "アンティーク金箔 · アイリスの鍵 · クリーム宮紙", "古董描金 · 鳶尾鑰匙 · 奶油宮紙"),
    "靛黑午夜 · 弯月睡猫 · 烛金星子": ("Indigo Midnight · Sleeping Moon Cat · Candle-Gold Stars",
        "藍黒の真夜中 · 眠る三日月の猫 · 燭金の星々", "靛黑午夜 · 彎月睡貓 · 燭金星子"),
    "塞纳河蓝 · 纸雕河桥 · 网格副刊": ("Seine Blue · Paper-Cut Bridge · Grid Supplement",
        "セーヌブルー · 切り絵の橋 · グリッド付録", "塞納河藍 · 紙雕河橋 · 網格副刊"),
    "蜜桃粉 × 鸢尾紫 · 情书火漆贴纸": ("Peach Pink × Iris Purple · Love-Letter Wax Stickers",
        "ピーチピンク × アイリスパープル · 恋文の蝋封ステッカー", "蜜桃粉 × 鳶尾紫 · 情書火漆貼紙"),
    "开心果绿 × 焦糖橙 · 雨棚咖啡馆": ("Pistachio Green × Caramel Orange · Awning Café",
        "ピスタチオグリーン × キャラメルオレンジ · 雨覆いカフェ", "開心果綠 × 焦糖橙 · 雨棚咖啡館"),
    "午夜蓝 × 月光金 · 星夜河波（强制深色）": ("Midnight Blue × Moonlight Gold · Starry River Waves (forced dark)",
        "ミッドナイトブルー × 月光ゴールド · 星夜の川波（強制ダーク）", "午夜藍 × 月光金 · 星夜河波（強制深色）"),
    "薰衣草紫 × 向日葵黄 · 田园明信片": ("Lavender Purple × Sunflower Yellow · Countryside Postcard",
        "ラベンダー紫 × ひまわり黄 · 田園のポストカード", "薰衣草紫 × 向日葵黃 · 田園明信片"),
    "朱砂爆裂 · 放射速度线": ("Vermilion Burst · Radial Speed Lines",
        "朱砂の炸裂 · 放射スピード線", "朱砂爆裂 · 放射速度線"),
    "樱粉爱心 · 星光闪烁": ("Sakura-Pink Heart · Twinkling Stars",
        "桜ピンクのハート · きらめく星", "櫻粉愛心 · 星光閃爍"),
    "墨夜黄线 · 静默推理（强制深色）": ("Ink-Night Yellow Lines · Silent Deduction (forced dark)",
        "墨夜の黄線 · 静かな推理（強制ダーク）", "墨夜黃線 · 靜默推理（強制深色）"),
    "撞色涂鸦 · Ben-Day 网点": ("Clashing-Color Graffiti · Ben-Day Dots",
        "撞色の落書き · ベンデイ網点", "撞色塗鴉 · Ben-Day 網點"),
}


def hx(v):
    return f"0x{v}"


# ---------------------------------------------------------------- Theme.swift
def palette_block(t):
    p = t["palette"]
    name = t["raw"]
    if t["fixed"]:
        c = lambda k: f"Color(UIColor(hex: {hx(p[k][0])}))"
        lines = [
            f"        bg: {c('bg')}, surface: {c('surface')},",
            f"        surface2: {c('surface2')}, surfaceSunken: {c('surfaceSunken')},",
            f"        ink: {c('ink')}, ink2: {c('ink2')}, ink3: {c('ink3')},",
            f"        line: {c('line')}, accent: {c('accent')},",
            f"        accentSoft: {c('accentSoft')}, onAccent: {c('onAccent')}, alwaysDark: true)",
        ]
    else:
        pr = lambda k: f"pair({hx(p[k][0])}, {hx(p[k][1])})"
        lines = [
            f"        bg: {pr('bg')}, surface: {pr('surface')},",
            f"        surface2: {pr('surface2')}, surfaceSunken: {pr('surfaceSunken')},",
            f"        ink: {pr('ink')}, ink2: {pr('ink2')}, ink3: {pr('ink3')},",
            f"        line: {pr('line')}, accent: {pr('accent')},",
            f"        accentSoft: {pr('accentSoft')}, onAccent: {pr('onAccent')})",
        ]
    return f"    private static let {name} = Self(\n" + "\n".join(lines)


def replace_block(text, marker, new_block):
    start = text.index(marker)
    end = text.index("\n\n", start)
    return text[:start] + new_block + text[end:]


def read_preserve_eol(path):
    raw = path.read_bytes().decode("utf-8")
    return raw, raw.replace("\r\n", "\n")


def write_preserve_eol(path, raw, text):
    if "\r\n" in raw:
        text = text.replace("\n", "\r\n")
    path.write_bytes(text.encode("utf-8"))


def patch_theme_swift(path):
    raw, text = read_preserve_eol(path)
    orig = text

    # 1) 12 套 ThemePalette
    for t in THEMES:
        marker = f"    private static let {t['raw']} = Self("
        assert marker in text, marker
        text = replace_block(text, marker, palette_block(t))

    # 2) ReaderPaper.resolve 的 12 套纸面（background, foreground, secondary=ink2, highlight=accentSoft, accent）
    for t in THEMES:
        p = t["palette"]
        def row(dark):
            g = lambda k: p[k][1] if dark else p[k][0]
            return (f"({hx(g('bg'))}, {hx(g('ink'))}, {hx(g('ink2'))}, "
                    f"{hx(g('accentSoft'))}, {hx(g('accent'))})")
        traw = t["raw"]
        if t["fixed"]:
            pat = re.compile(rf"case \(\.{traw}, _\): \(0x[0-9A-F]{{6}}.*?\)")
            text, n = pat.subn(f"case (.{traw}, _): {row(True)}", text)
            assert n == 1, (traw, n)
        else:
            for dark, flag in ((False, "false"), (True, "true")):
                pat = re.compile(rf"case \(\.{traw}, {flag}\): \(0x[0-9A-F]{{6}}.*?\)")
                text, n = pat.subn(f"case (.{traw}, {flag}): {row(dark)}", text)
                assert n == 1, (traw, flag, n)

    # 3) collectionDescription 文案
    for traw, old in OLD_DESC.items():
        new = NEW_DESC[traw]
        assert f'case .{traw}: "{old}"' in text, traw
        text = text.replace(f'case .{traw}: "{old}"', f'case .{traw}: "{new}"')

    # 4) 贴纸色
    repl = [
        ("case .parisLove: .dynamicLight(0x8650A5, 0xC7A1E4)",
         "case .parisLove: .dynamicLight(0x7A4FB0, 0xC7A1E4)"),
        ("case .leftBankCafe: .dynamicLight(0xE87950, 0xF0A07D)",
         "case .leftBankCafe: .dynamicLight(0xD96C3F, 0xF0A07D)"),
        ("case .provenceHoliday: .dynamicLight(0xE77560, 0xF0A18E)",
         "case .provenceHoliday: .dynamicLight(0xD96A5B, 0xF0A18E)"),
        ("case .leftBankCafe: .dynamicLight(0x72B5D0, 0x8CCBE0)",
         "case .leftBankCafe: .dynamicLight(0x5FA8CC, 0x8CCBE0)"),
        ("case .provenceHoliday: .dynamicLight(0xF2BF3E, 0xF2BF3E)",
         "case .provenceHoliday: .dynamicLight(0xF5C542, 0xF5C542)"),
        ("case .parisLove: .dynamicLight(0xF5A4BA, 0x713C63)",
         "case .parisLove: .dynamicLight(0xF7A8C4, 0x6E3A5E)"),
        ("case .leftBankCafe: .dynamicLight(0xADD8D2, 0x365D5A)",
         "case .leftBankCafe: .dynamicLight(0xA8DCD6, 0x33584F)"),
        ("case .seineNight: Color(hex: 0x343B70)",
         "case .seineNight: Color(hex: 0x2E3468)"),
        ("case .provenceHoliday: .dynamicLight(0xB9DEED, 0x36566B)",
         "case .provenceHoliday: .dynamicLight(0xBFE3F0, 0x334F63)"),
        ("var stickerInk: Color { isFrenchStickerbook ? Color(hex: 0x382A3D) : ThemePalette.palette(for: self).ink }",
         "var stickerInk: Color {\n"
         "        switch self {\n"
         "        case .parisLove: Color(hex: 0x382A3D)\n"
         "        case .leftBankCafe: Color(hex: 0x33443C)\n"
         "        case .seineNight: Color(hex: 0xFFF0D1)\n"
         "        case .provenceHoliday: Color(hex: 0x483253)\n"
         "        default: ThemePalette.palette(for: self).ink\n"
         "        }\n"
         "    }"),
        # 5) 扉页底板
        ("case .soundField: Color(hex: 0x14101B)", "case .soundField: Color(hex: 0x0E0B18)"),
        ("var plateInk: Color { self == .soundField ? Color(hex: 0xF4ECDF) : ThemePalette.palette(for: self).ink }",
         "var plateInk: Color { self == .soundField ? Color(hex: 0xF5EDDF) : ThemePalette.palette(for: self).ink }"),
    ]
    for old, new in repl:
        assert old in text, old[:60]
        text = text.replace(old, new)

    # 6) EditionBloom 支持按主题主色上色（基础四款保持原固定色）
    old_bloom = """struct EditionBloom: View {
    let index: Int
    static let colors: [UInt32] = [0x8E3A4C, 0xA8842C, 0x2E4E8F, 0xE8C26A, 0xC43743, 0x46765C]
    var body: some View {
        let petal = Color(hex: Self.colors[index % Self.colors.count])"""
    new_bloom = """struct EditionBloom: View {
    let index: Int
    var color: Color? = nil
    static let colors: [UInt32] = [0x8E3A4C, 0xA8842C, 0x2E4E8F, 0xE8C26A, 0xC43743, 0x46765C]
    var body: some View {
        let petal = color ?? Color(hex: Self.colors[index % Self.colors.count])"""
    assert old_bloom in text
    text = text.replace(old_bloom, new_bloom)

    # 所有 EditionBloom 调用点统一加 color 参数：版藏主题用主色，基础主题保持原固定色
    bloom_pat = re.compile(
        r"EditionBloom\(index: (\((?:Theme\.direction|theme)\.collectionIndex \?\? 1\) - 1)\)")
    def bloom_sub(m):
        expr = m.group(1)                      # (Theme.direction.collectionIndex ?? 1) - 1
        src = "Theme.direction" if "Theme.direction" in expr else "theme"
        return (f"EditionBloom(index: {expr},\n"
                f"                             color: {src}.collectionIndex == nil ? nil : ThemePalette.palette(for: {src}).accent)")
    text, n = bloom_pat.subn(bloom_sub, text)
    assert n == 6, n  # 6 处 EditionBloom 调用点

    assert text != orig
    write_preserve_eol(path, raw, text)
    print(f"patched {path.relative_to(ROOT)}")


# ---------------------------------------------------------------- 测试期望
def patch_native_core_tests(path):
    raw, text = read_preserve_eol(path)
    for t in THEMES:
        p = t["palette"]
        if t["fixed"]:
            expected = f"({hx(p['bg'][0])}, {hx(p['accent'][0])})"
            pat = re.compile(rf"case \.{t['raw']}: \(0x[0-9A-F]{{6}}, 0x[0-9A-F]{{6}}\)")
            text, n = pat.subn(f"case .{t['raw']}: {expected}", text)
            assert n == 1, (t["raw"], n)
        else:
            expected = (f"dark ? ({hx(p['bg'][1])}, {hx(p['accent'][1])}) : "
                        f"({hx(p['bg'][0])}, {hx(p['accent'][0])})")
            pat = re.compile(rf"case \.{t['raw']}: dark \? \(0x[0-9A-F]{{6}}, 0x[0-9A-F]{{6}}\) : \(0x[0-9A-F]{{6}}, 0x[0-9A-F]{{6}}\)")
            text, n = pat.subn(f"case .{t['raw']}: {expected}", text)
            assert n == 1, (t["raw"], n)
    write_preserve_eol(path, raw, text)
    print(f"patched {path.relative_to(ROOT)}")


def patch_reamium_prefs_tests(path):
    text = path.read_text(encoding="utf-8")
    for t in THEMES:
        p = t["palette"]
        traw = t["raw"]
        def row(dark):
            g = lambda k: p[k][1] if dark else p[k][0]
            return (f"[0x{g('bg')}, 0x{g('ink')}, 0x{g('ink2')}, 0x{g('accentSoft')}, 0x{g('accent')}]")
        if t["fixed"]:
            pat = re.compile(rf"\(\.{traw}, \[0x[0-9A-F]{{6}}.*?\], \[0x[0-9A-F]{{6}}.*?\]\)")
            text, n = pat.subn(f"(.{traw}, {row(True)}, {row(True)})", text)
            assert n == 1, (traw, n)
        else:
            pat = re.compile(rf"\(\.{traw}, \[0x[0-9A-F]{{6}}.*?\], \[0x[0-9A-F]{{6}}.*?\]\)")
            text, n = pat.subn(f"(.{traw}, {row(False)}, {row(True)})", text)
            assert n == 1, (traw, n)
    path.write_text(text, encoding="utf-8")
    print(f"patched {path.relative_to(ROOT)}")


# ---------------------------------------------------------------- 本地化
def xcstrings_entry(key, en, ja, hant):
    return (
        f'    "{key}": {{\n'
        f'      "localizations": {{\n'
        f'        "en": {{ "stringUnit": {{ "state": "translated", "value": "{en}" }} }},\n'
        f'        "ja": {{ "stringUnit": {{ "state": "translated", "value": "{ja}" }} }},\n'
        f'        "zh-Hans": {{ "stringUnit": {{ "state": "translated", "value": "{key}" }} }},\n'
        f'        "zh-Hant": {{ "stringUnit": {{ "state": "translated", "value": "{hant}" }} }}\n'
        f'      }}\n'
        f'    }},\n')


def patch_localizable(path):
    text = path.read_text(encoding="utf-8")
    # 文案区整体替换：从第一条旧描述到「普罗旺斯假日」旧描述条目结束，换成 NO.Ⅰ–Ⅻ 共 12 条新描述
    first_old = OLD_DESC["parisLove"]
    last_old = OLD_DESC["provenceHoliday"]
    start = text.index(f'    "{first_old}": {{')
    anchor = text.index(f'    "{last_old}": {{')
    end = text.index("    },\n", anchor) + len("    },\n")
    block = ""
    for t in THEMES:  # spec 顺序即 NO.Ⅰ–Ⅻ
        new = NEW_DESC[t["raw"]]
        en, ja, hant = TRANSLATIONS[new]
        block += xcstrings_entry(new, en, ja, hant)
    text = text[:start] + block + text[end:]
    d = json.loads(text)
    assert len(d["strings"]) == 1170 - 4 + 12, len(d["strings"])
    for raw in OLD_DESC:
        assert NEW_DESC[raw] in d["strings"], raw
        assert OLD_DESC[raw] not in d["strings"], raw
    path.write_text(text, encoding="utf-8")
    print(f"patched {path.relative_to(ROOT)} (xcstrings)")


# ---------------------------------------------------------------- 插画
def patch_art():
    art_dir = Path(__file__).parent / "art"
    assets = ROOT / "Tingye/Resources/Assets.xcassets"
    for t in THEMES:
        src = art_dir / f"Edition-{t['raw']}.svg"
        dst = assets / f"Edition-{t['raw']}.imageset" / "art.svg"
        assert dst.exists(), dst
        dst.write_text(src.read_text(encoding="utf-8"), encoding="utf-8")
        print(f"art -> {dst.relative_to(ROOT)}")


def main():
    patch_theme_swift(ROOT / "Tingye/Theme.swift")
    patch_native_core_tests(ROOT / "TingyeTests/NativeCoreTests.swift")
    patch_reamium_prefs_tests(ROOT / "TingyeTests/ReadiumPreferencesTests.swift")
    patch_localizable(ROOT / "Tingye/Resources/Localizable.xcstrings")
    patch_art()
    print("done")


if __name__ == "__main__":
    main()
