# -*- coding: utf-8 -*-
"""v39 全新主题规格：16 套主题（4 基础 + 4 法式浪漫 + 4 法式贴纸 + 4 漫画）全部换成新概念。

存储 ID（rawValue）全部保持不变，强制深色名单（night / soundField / seineNight / mangaNoir）也不变，
落地时无需迁移。palette 与 ThemePalette 一一对应；fixed=True 为固定深色（只填一份）。
对比度规则同 check.py：正文 >= 4.5:1，控件轨道（ink3）>= 3:1。
"""

GOLD = "C9A227"
LEAF = "5E7A52"

PALETTE_KEYS = ["bg", "surface", "surface2", "surfaceSunken", "ink", "ink2", "ink3",
                "line", "accent", "accentSoft", "onAccent"]


def P(**kw):
    return kw


def D(h):
    return (h, h)


THEMES = [
    # ================================================================ 基础 · 日常四款
    dict(raw="terracotta", numeral="·1", group="essential", old="赤陶书刊",
         title="宣纸朱印", tag="Rice Paper · Seal",
         desc="生宣米白 · 朱砂印泥 · 竖排书香", motto="", fixed=False, radius=12,
         palette=P(bg=("F7F2E7", "221B18"), surface=("FDFAF2", "2D2420"),
                   surface2=("EFE6D4", "3A2E29"), surfaceSunken=("E8DEC9", "18120F"),
                   ink=("2A2320", "F5EADD"), ink2=("4E433C", "DCCBBE"), ink3=("675A50", "BFA999"),
                   line=("D8CCB6", "4E3D35"), accent=("A3301F", "F59E89"),
                   accentSoft=("F6E0D6", "4A2A22"), onAccent=("FFF8EE", "2E120C"))),
    dict(raw="moss", numeral="·2", group="essential", old="苔庭",
         title="竹影青瓷", tag="Bamboo · Celadon",
         desc="青瓷釉色 · 竹影婆娑 · 清晨窗纱", motto="", fixed=False, radius=16,
         palette=P(bg=("ECF3EE", "17241F"), surface=("F6FAF6", "1F2F29"),
                   surface2=("DCEAE2", "293D35"), surfaceSunken=("D4E3DA", "101A16"),
                   ink=("1B2E27", "E4F2EA"), ink2=("365248", "C3DACD"), ink3=("496358", "A2BFB1"),
                   line=("B5CDC0", "3A5448"), accent=("1F6B57", "8FD6BE"),
                   accentSoft=("D6EBE2", "24443A"), onAccent=("F4FBF7", "0E241D"))),
    dict(raw="press", numeral="·3", group="essential", old="铅字",
         title="墨白", tag="Monochrome Ink",
         desc="冷灰纸面 · 浓墨正文 · 极简无彩", motto="", fixed=False, radius=8,
         palette=P(bg=("F4F4F2", "1A1B1D"), surface=("FFFFFF", "232427"),
                   surface2=("E7E8E6", "2E3034"), surfaceSunken=("DDDEDC", "121315"),
                   ink=("17181A", "F0F0EE"), ink2=("3B3D41", "D0D1D3"), ink3=("55585D", "A9ACB1"),
                   line=("C4C6C8", "45484D"), accent=("1E2530", "E4E7EC"),
                   accentSoft=("E3E6EA", "383D45"), onAccent=("FFFFFF", "1A1D22"))),
    dict(raw="night", numeral="·4", group="essential", old="夜航",
         title="夜读灯", tag="Reading Lamp",
         desc="深海墨蓝 · 琥珀台灯 · 护眼夜读（强制深色）", motto="", fixed=True, radius=14,
         palette=P(bg=D("14202A"), surface=D("1B2A36"), surface2=D("233543"),
                   surfaceSunken=D("0D161D"), ink=D("F3E8D4"), ink2=D("D3CCBE"), ink3=D("ADA898"),
                   line=D("354757"), accent=D("F2B65E"), accentSoft=D("33382F"), onAccent=D("2A1C08"))),

    # ================================================================ 精品 · 法式浪漫 NO.Ⅰ–Ⅳ
    dict(raw="paperEdit", numeral="Ⅰ", group="premium", old="波尔多",
         title="吉维尼睡莲", tag="Giverny",
         desc="莫奈睡莲 · 池水青绿 · 紫藤花廊", motto="Impression", fixed=False, radius=18,
         palette=P(bg=("F1F4EE", "172221"), surface=("FAFBF6", "1F2D2C"),
                   surface2=("E2EBE3", "293A39"), surfaceSunken=("DCE5DC", "101818"),
                   ink=("1F2D2B", "E9F2EC"), ink2=("41524F", "C9D8D2"), ink3=("566663", "A6B9B3"),
                   line=("C2D2C8", "3B5150"), accent=("24675F", "93D3C7"),
                   accentSoft=("E3E2F1", "33344D"), onAccent=("F6FBF8", "0E2522")),
         art2="9A86C8"),
    dict(raw="distantPeaks", numeral="Ⅱ", group="premium", old="凡尔赛",
         title="香榭香氛", tag="Parfumerie",
         desc="琥珀香水瓶 · 玫瑰金 · 丝绒缎带", motto="Eau de rêve", fixed=False, radius=20,
         palette=P(bg=("FAF1EB", "1F1716"), surface=("FFFAF6", "2A201E"),
                   surface2=("F3E2D8", "372A27"), surfaceSunken=("EEDDD2", "151010"),
                   ink=("2C1E1B", "F6E9E2"), ink2=("57423C", "DCC5BC"), ink3=("6E5750", "BCA299"),
                   line=("E0CCC0", "4C3A35"), accent=("94452F", "F2AC8E"),
                   accentSoft=("F6E1D6", "472E26"), onAccent=("FFF8F3", "2E140C")),
         art2="D9A066"),
    dict(raw="swissGrid", numeral="Ⅲ", group="premium", old="塞纳河",
         title="蔚蓝海岸", tag="Côte d’Azur",
         desc="地中海蓝 · 柠檬黄 · 条纹遮阳伞", motto="Soleil bleu", fixed=False, radius=12,
         palette=P(bg=("F3F8FB", "0F1B26"), surface=("FFFFFF", "162533"),
                   surface2=("E1EEF6", "1E3142"), surfaceSunken=("EAF2F8", "09121A"),
                   ink=("132433", "E8F3FA"), ink2=("39506A", "C1D5E4"), ink3=("4D637A", "9CB4C8"),
                   line=("C1D6E6", "2E4559"), accent=("0B5A8C", "8CCBF2"),
                   accentSoft=("FFF2C2", "2E3A1E"), onAccent=("F6FBFF", "082033")),
         plate="accentSoft", art2="F4C83E"),
    dict(raw="soundField", numeral="Ⅳ", group="premium", old="午夜巴黎",
         title="歌剧魅影", tag="Opéra Garnier",
         desc="丝绒绯红 · 香槟水晶灯 · 金色包厢（强制深色）", motto="Encore", fixed=True, radius=22,
         palette=P(bg=D("1A0F14"), surface=D("26161D"), surface2=D("341E27"),
                   surfaceSunken=D("10090C"), ink=D("F7EADF"), ink2=D("D8C2BC"), ink3=D("B49C97"),
                   line=D("4D2F38"), accent=D("F0C987"), accentSoft=D("4A1E2A"), onAccent=D("2B1A06")),
         plate="12090D", art2="B8283F"),

    # ================================================================ 精品 · 法式贴纸 NO.Ⅴ–Ⅷ
    dict(raw="parisLove", numeral="Ⅴ", group="sticker", old="巴黎情书",
         title="蒙马特画室", tag="Atelier Montmartre",
         desc="贝雷帽红 × 钴蓝 · 调色盘与画笔", motto="Peindre la vie", fixed=False, radius=20,
         palette=P(bg=("FBF3E9", "231A22"), surface=("FFFAF3", "2F222C"),
                   surface2=("F5E3D6", "3D2C38"), surfaceSunken=("F1E2D2", "181117"),
                   ink=("2F2430", "FBEFE6"), ink2=("594853", "E1CDD3"), ink3=("6B5863", "C3AAB4"),
                   line=("E2A99A", "6A4A58"), accent=("B0322E", "FF9C8F"),
                   accentSoft=("FBDCD4", "50292A"), onAccent=("FFFAF3", "35100E")),
         sticker=dict(secondary=("2F5FA8", "8FB2EE"), tertiary=D("F2C14E"),
                      sky=("F6D9C6", "5A3A48"), ink="2F2430")),
    dict(raw="leftBankCafe", numeral="Ⅵ", group="sticker", old="左岸咖啡",
         title="晨间面包坊", tag="Boulangerie",
         desc="麦穗金 × 草莓红 · 法棍与可颂", motto="Bon appétit", fixed=False, radius=10,
         palette=P(bg=("FBF4E3", "241C14"), surface=("FFFBF0", "30261B"),
                   surface2=("F4E4C2", "3E3122"), surfaceSunken=("EFE3C8", "18120C"),
                   ink=("3A2A1A", "FAEEDB"), ink2=("5E4A35", "DFCCB2"), ink3=("6E5840", "C4AD8C"),
                   line=("D9B97E", "5E4A30"), accent=("8A4B12", "F2B872"),
                   accentSoft=("F6E2BF", "4A361E"), onAccent=("FFFBF0", "2E1A06")),
         sticker=dict(secondary=("D9475B", "F28C9A"), tertiary=D("E8B04B"),
                      sky=("F8DFB9", "4F3B28"), ink="3A2A1A")),
    dict(raw="seineNight", numeral="Ⅶ", group="sticker", old="塞纳星夜",
         title="国庆烟火", tag="Feu du 14 Juillet",
         desc="铁塔夜空 × 三色烟火 · 节日焰光（强制深色）", motto="Vive la fête", fixed=True, radius=26,
         palette=P(bg=D("0E1433"), surface=D("1A2250"), surface2=D("252E63"),
                   surfaceSunken=D("080C24"), ink=D("FFF3E4"), ink2=D("D6D2EE"), ink3=D("B9B4DA"),
                   line=D("4C5591"), accent=D("FFB86B"), accentSoft=D("3E3360"), onAccent=D("2E1A05")),
         sticker=dict(secondary=D("FF6B8B"), tertiary=D("6BC8FF"), sky=D("1C2560"), ink="FFF3E4")),
    dict(raw="provenceHoliday", numeral="Ⅷ", group="sticker", old="普罗旺斯假日",
         title="诺曼底海风", tag="Brise de Normandie",
         desc="海魂衫藏青 × 灯塔红 · 沙滩明信片", motto="Le large", fixed=False, radius=22,
         palette=P(bg=("F2F6F8", "121C2A"), surface=("FFFFFF", "1A2638"),
                   surface2=("DCE9F2", "233249"), surfaceSunken=("E6EEF3", "0B121C"),
                   ink=("17263D", "ECF2F8"), ink2=("3A4C66", "C6D3E2"), ink3=("4C5E78", "A3B4C8"),
                   line=("9DB6CF", "3A4E6A"), accent=("1F3F7A", "9DB9F0"),
                   accentSoft=("DCE6F7", "26365A"), onAccent=("F7FAFF", "0D1A33")),
         sticker=dict(secondary=("D9473F", "F2908A"), tertiary=D("F2C978"),
                      sky=("BFE0F2", "2A4660"), ink="17263D")),

    # ================================================================ 漫画 · 连环画 NO.Ⅸ–Ⅻ
    dict(raw="mangaShonen", numeral="Ⅸ", group="manga", old="热血少年",
         title="机甲出击", tag="Mecha Launch",
         desc="钢铁灰 · 警示橙 · 推进器尾焰", sfx="ガシャン!", fixed=False, radius=3,
         palette=P(bg=("F1F2F0", "16181A"), surface=("FFFFFF", "202326"),
                   surface2=("E2E4E1", "2B2F33"), surfaceSunken=("D8DAD7", "0E1011"),
                   ink=("15181B", "F1F3F2"), ink2=("3E4348", "CCD1D4"), ink3=("575D63", "A3AAB0"),
                   line=("BFC3C6", "3E444A"), accent=("B34700", "FF9447"),
                   accentSoft=("FDEDE0", "4A2A14"), onAccent=("FFFFFF", "1F0D00"))),
    dict(raw="mangaShojo", numeral="Ⅹ", group="manga", old="少女星光",
         title="魔法少女", tag="Magical Girl",
         desc="薰衣草紫 · 薄荷星杖 · 变身光环", sfx="キラリン♪", fixed=False, radius=14,
         palette=P(bg=("F8F4FF", "1B1526"), surface=("FFFFFF", "251D33"),
                   surface2=("ECE3FB", "322742"), surfaceSunken=("E4D9F7", "120D1A"),
                   ink=("261A38", "F4EEFF"), ink2=("52436A", "D8CCEE"), ink3=("67587F", "B6A8CF"),
                   line=("D8C8F0", "463A5C"), accent=("6E35B8", "CDA8FF"),
                   accentSoft=("D8F5EC", "2A3F3A"), onAccent=("FFFFFF", "200A3A")),
         art2="3CC9A0"),
    dict(raw="mangaNoir", numeral="Ⅺ", group="manga", old="暗夜推理",
         title="赛博霓虹", tag="Cyber Neon",
         desc="漆黑雨夜 · 青色霓虹 · 故障信号（强制深色）", sfx="ザザッ…", fixed=True, radius=2,
         palette=P(bg=D("0B0D12"), surface=D("141820"), surface2=D("1C222C"),
                   surfaceSunken=D("05070A"), ink=D("E9F6F7"), ink2=D("BFD3D6"), ink3=D("8FA6AA"),
                   line=D("2A3542"), accent=D("3EF0DC"), accentSoft=D("102C2E"), onAccent=D("04201D")),
         art2="FF4FA3"),
    dict(raw="mangaPop", numeral="Ⅻ", group="manga", old="波普涂鸦",
         title="四格日常", tag="Yonkoma Days",
         desc="薄荷奶绿 · 番茄红 · 四格分镜", sfx="ほっこり", fixed=False, radius=6,
         palette=P(bg=("EAF6E6", "141C16"), surface=("FBFFF8", "1C261F"),
                   surface2=("D6EDCF", "26332A"), surfaceSunken=("DDEED6", "0C120E"),
                   ink=("17241A", "ECF7EC"), ink2=("3A4D3E", "C8DCC9"), ink3=("4D6151", "A3BCA6"),
                   line=("17241A", "3A4D3E"), accent=("C2331F", "FF8A75"),
                   accentSoft=("FFE9E3", "4A2219"), onAccent=("FFFFFF", "2A0A04")),
         art2="F5C542"),
]


def palette(theme, mode):
    """mode: 'light' | 'dark' -> {key: 'RRGGBB'}"""
    return {k: theme["palette"][k][0 if mode == "light" else 1] for k in PALETTE_KEYS}
