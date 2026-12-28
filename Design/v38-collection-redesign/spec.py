# -*- coding: utf-8 -*-
"""v38 主题重设计规格：12 套主题（8 精品 + 4 漫画）的新配色与文案。

存储 ID（rawValue）全部保持不变，升级时无需迁移。
palette 字段与 ThemePalette 一一对应；fixed=True 的主题为固定深色（pair 只填一份）。
所有文本对比度需满足 WCAG：正文 >= 4.5:1，功能控件轨道（ink3）>= 3:1，见 check.py。
"""

GOLD = "C9A227"      # 浪漫主义金箔（仅用于插画，不出现在 UI 文本色）
LEAF = "6E7A52"      # 插画叶片绿

# key 顺序即 ThemePalette 初始化顺序
PALETTE_KEYS = ["bg", "surface", "surface2", "surfaceSunken", "ink", "ink2", "ink3",
                "line", "accent", "accentSoft", "onAccent"]

THEMES = [
    # ---------------------------------------------------------------- 精品 NO.01–04
    dict(
        raw="paperEdit", numeral="Ⅰ", group="premium",
        title="波尔多", tag="Bordeaux",
        desc="赤褐酒红 · 火漆玫瑰 · 象牙信笺",
        motto="Amour fou",
        fixed=False,
        palette=dict(
            bg=("F6EEE0", "211722"), surface=("FCF7EC", "2B212A"),
            surface2=("F0E6D2", "382C36"), surfaceSunken=("EAE0C6", "181117"),
            ink=("2E1F26", "F3E6DC"), ink2=("5D4A52", "D8C2C9"),
            ink3=("6E5862", "B79FA9"), line=("D9C7B2", "4F3C46"),
            accent=("701F30", "EFA3B2"), accentSoft=("F2DFD8", "473039"),
            onAccent=("FBF4EA", "2A1218")),
        radius=14,
        art="paperEdit",
    ),
    dict(
        raw="distantPeaks", numeral="Ⅱ", group="premium",
        title="凡尔赛", tag="Versailles",
        desc="古董描金 · 鸢尾钥匙 · 奶油宫纸",
        motto="Joie de vivre",
        fixed=False,
        palette=dict(
            bg=("FAF4E6", "1C1815"), surface=("FFFDF4", "26231F"),
            surface2=("F1E8CE", "332E27"), surfaceSunken=("F4ECD8", "12110E"),
            ink=("262117", "F2ECDC"), ink2=("575040", "D8CFB8"),
            ink3=("6F6752", "B4AA8E"), line=("DCD2B6", "464034"),
            accent=("7A5510", "E8C96F"), accentSoft=("F0E5C0", "3C3524"),
            onAccent=("FFFDF4", "241D0C")),
        radius=18,
        art="distantPeaks",
    ),
    dict(
        raw="swissGrid", numeral="Ⅲ", group="premium",
        title="塞纳河", tag="La Seine",
        desc="塞纳河蓝 · 纸雕河桥 · 网格副刊",
        motto="Lumière",
        fixed=False,
        palette=dict(
            bg=("F5F8FC", "111827"), surface=("FFFFFF", "192233"),
            surface2=("E8EFF7", "222D45"), surfaceSunken=("F0F4FA", "0B101C"),
            ink=("1A2434", "EAF1FA"), ink2=("42526A", "C4D0E2"),
            ink3=("54647E", "9CACC6"), line=("C6D2E2", "33415C"),
            accent=("1D4FA3", "A9C6F2"), accentSoft=("DFE9F8", "1F2C4E"),
            onAccent=("F7FAFF", "0E1626")),
        radius=10,
        plate="accentSoft",   # 扉页底板沿用 accentSoft（与现行行为一致）
        art="swissGrid",
    ),
    dict(
        raw="soundField", numeral="Ⅳ", group="premium",
        title="午夜巴黎", tag="Minuit à Paris",
        desc="靛黑午夜 · 弯月睡猫 · 烛金星子",
        motto="Bonne nuit",
        fixed=True,
        palette=dict(
            bg=("131022",)*2, surface=("1D1730",)*2, surface2=("2A2140",)*2,
            surfaceSunken=("0C0916",)*2, ink=("F5EDDF",)*2, ink2=("CFC3AC",)*2,
            ink3=("A89C86",)*2, line=("3B3152",)*2, accent=("EFC96E",)*2,
            accentSoft=("332A48",)*2, onAccent=("2A1F0A",)*2),
        plate="0E0B18",        # 扉页底板比 bg 更深一档
        radius=22,
        art="soundField",
    ),
    # ---------------------------------------------------------------- 法式贴纸 NO.05–08
    dict(
        raw="parisLove", numeral="Ⅴ", group="sticker",
        title="巴黎情书", tag="Lettre d’amour",
        desc="蜜桃粉 × 鸢尾紫 · 情书火漆贴纸",
        motto="Une lettre pour toi",
        fixed=False,
        palette=dict(
            bg=("FFF0EA", "2C1A2C"), surface=("FFF9F3", "3A2340"),
            surface2=("FFE3EC", "4A2C50"), surfaceSunken=("F9E2DA", "201224"),
            ink=("4A2740", "FFF0E8"), ink2=("6E4459", "F0CBD8"),
            ink3=("7C5568", "DCB3C6"), line=("DE8FA4", "75506F"),
            accent=("A12C55", "FF9EB9"), accentSoft=("FFD6E0", "57304B"),
            onAccent=("FFF9F3", "321624")),
        sticker=dict(secondary=("7A4FB0", "C7A1E4"), tertiary=("F7BD47",)*2,
                     sky=("F7A8C4", "6E3A5E"), ink="382A3D"),
        radius=22,
        art="parisLove",
    ),
    dict(
        raw="leftBankCafe", numeral="Ⅵ", group="sticker",
        title="左岸咖啡", tag="Café Rive Gauche",
        desc="开心果绿 × 焦糖橙 · 雨棚咖啡馆",
        motto="À la carte, avec douceur",
        fixed=False,
        palette=dict(
            bg=("F5F0DB", "1C2A25"), surface=("FFF9E7", "253830"),
            surface2=("DFE9B4", "334A38"), surfaceSunken=("EAE3C6", "131F1B"),
            ink=("33443C", "F6F0D9"), ink2=("4C6050", "CDDDBF"),
            ink3=("55634E", "B5C9A6"), line=("8FA678", "4D6551"),
            accent=("2F6B4A", "93D6AC"), accentSoft=("DFE9B4", "2F4A38"),
            onAccent=("FFF9E7", "14251A")),
        sticker=dict(secondary=("D96C3F", "F0A07D"), tertiary=("5FA8CC", "8CCBE0"),
                     sky=("A8DCD6", "33584F"), ink="33443C"),
        radius=7,
        art="leftBankCafe",
    ),
    dict(
        raw="seineNight", numeral="Ⅶ", group="sticker",
        title="塞纳星夜", tag="Nuit sur la Seine",
        desc="午夜蓝 × 月光金 · 星夜河波（强制深色）",
        motto="La lune écoute avec toi",
        fixed=True,
        palette=dict(
            bg=("151A3E",)*2, surface=("272B58",)*2, surface2=("323670",)*2,
            surfaceSunken=("0F122E",)*2, ink=("FFF0D1",)*2, ink2=("D8C9ED",)*2,
            ink3=("CDBFE0",)*2, line=("6A6AA6",)*2, accent=("FFCB5C",)*2,
            accentSoft=("524578",)*2, onAccent=("302543",)*2),
        sticker=dict(secondary=("EE82AE",)*2, tertiary=("79C4E3",)*2,
                     sky=("2E3468",)*2, ink="FFF0D1"),
        radius=26,
        art="seineNight",
    ),
    dict(
        raw="provenceHoliday", numeral="Ⅷ", group="sticker",
        title="普罗旺斯假日", tag="Dimanche en Provence",
        desc="薰衣草紫 × 向日葵黄 · 田园明信片",
        motto="Un dimanche au soleil",
        fixed=False,
        palette=dict(
            bg=("F6EFDD", "261B33"), surface=("FFF9E9", "332441"),
            surface2=("E6D0F5", "453054"), surfaceSunken=("EDE2CB", "1B1226"),
            ink=("483253", "FBF0E3"), ink2=("654C6F", "E0CDE8"),
            ink3=("6A4E72", "CBB2D8"), line=("B59BCA", "665074"),
            accent=("7442A8", "C9A0F0"), accentSoft=("E6D0F5", "523866"),
            onAccent=("FFF9E9", "291533")),
        sticker=dict(secondary=("D96A5B", "F0A18E"), tertiary=("F5C542",)*2,
                     sky=("BFE3F0", "334F63"), ink="483253"),
        radius=24,
        art="provenceHoliday",
    ),
    # ---------------------------------------------------------------- 漫画 NO.09–12
    dict(
        raw="mangaShonen", numeral="Ⅸ", group="manga",
        title="热血少年", tag="Shonen Burst",
        desc="朱砂爆裂 · 放射速度线",
        sfx="ドンッ!",
        fixed=False,
        palette=dict(
            bg=("FFF8EA", "1A1512"), surface=("FFFFFF", "241E18"),
            surface2=("F7EDD8", "2E2620"), surfaceSunken=("F0E3CA", "140F0B"),
            ink=("1A1512", "FFF3E0"), ink2=("4A423A", "E8D5BC"),
            ink3=("6E6255", "C9B294"), line=("D9CCB2", "4A3E33"),
            accent=("C42517", "FF6B52"), accentSoft=("FCE9E4", "4A1F1A"),
            onAccent=("FFFFFF", "1A0B0A")),
        radius=2,
        art="mangaShonen",
    ),
    dict(
        raw="mangaShojo", numeral="Ⅹ", group="manga",
        title="少女星光", tag="Shojo Sparkle",
        desc="樱粉爱心 · 星光闪烁",
        sfx="キラッ☆",
        fixed=False,
        palette=dict(
            bg=("FFF5F9", "1E1419"), surface=("FFFFFF", "2A1B22"),
            surface2=("FBE3EE", "3A2430"), surfaceSunken=("F6D8E4", "170E13"),
            ink=("2B1622", "FFEFF5"), ink2=("5C3A4A", "E8C3D2"),
            ink3=("7A5568", "C79FB2"), line=("EAC3D2", "4A2E3B"),
            accent=("C22556", "FF8FBB"), accentSoft=("FDE3EE", "472033"),
            onAccent=("FFFFFF", "2A0E1C")),
        radius=12,
        art="mangaShojo",
    ),
    dict(
        raw="mangaNoir", numeral="Ⅺ", group="manga",
        title="暗夜推理", tag="Noir Panel",
        desc="墨夜黄线 · 静默推理（强制深色）",
        sfx="……",
        fixed=True,
        palette=dict(
            bg=("0F0F16",)*2, surface=("1A1A24",)*2, surface2=("24242F",)*2,
            surfaceSunken=("08080D",)*2, ink=("F2F0E9",)*2, ink2=("C9C6BC",)*2,
            ink3=("9B988F",)*2, line=("3B3B4A",)*2, accent=("FFC93C",)*2,
            accentSoft=("2E2A18",)*2, onAccent=("1A1405",)*2),
        radius=2,
        art="mangaNoir",
    ),
    dict(
        raw="mangaPop", numeral="Ⅻ", group="manga",
        title="波普涂鸦", tag="Pop Graffiti",
        desc="撞色涂鸦 · Ben-Day 网点",
        sfx="バンッ!",
        fixed=False,
        palette=dict(
            bg=("FFDF4E", "191919"), surface=("FFF7D9", "232323"),
            surface2=("F6D03F", "2E2E2E"), surfaceSunken=("EDC32F", "111111"),
            ink=("141414", "FFF3C4"), ink2=("3D3D3D", "E8DCA8"),
            ink3=("525252", "C4B878"), line=("141414", "4A4A4A"),
            accent=("0F53A8", "74C0FC"), accentSoft=("D9EAFC", "12315A"),
            onAccent=("FFFFFF", "0B2545")),
        radius=0,
        art="mangaPop",
    ),
]


def palette(theme, mode):
    """mode: 'light' | 'dark' -> {key: 'RRGGBB'}"""
    out = {}
    for k in PALETTE_KEYS:
        pair = theme["palette"][k]
        out[k] = pair[0] if mode == "light" else pair[1]
    return out
