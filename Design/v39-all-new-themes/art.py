# -*- coding: utf-8 -*-
"""v39 全新插画：16 套主题各一张 Edition-<rawValue> SVG 母版。
基础四款为 622 极简扁平；法式浪漫为 622 饰框；法式贴纸为 622 圆角硬描边场景；漫画为 240 分镜。"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from spec import THEMES, palette, GOLD, LEAF

BY_RAW = {t["raw"]: t for t in THEMES}
W = 'xmlns="http://www.w3.org/2000/svg"'


def _svg(size, bg, inner, rx=0):
    return (f'<svg {W} width="{size}" height="{size}" viewBox="0 0 {size} {size}">'
            f'<rect width="{size}" height="{size}" rx="{rx}" fill="#{bg}"/>{inner}</svg>')


def _poly(cx, cy, n, r1, r2, rot=0):
    pts = []
    for i in range(n * 2):
        a = math.radians(rot + i * 180 / n)
        r = r1 if i % 2 == 0 else r2
        pts.append(f"{cx + r * math.cos(a):.1f},{cy + r * math.sin(a):.1f}")
    return " ".join(pts)


def _spark(x, y, s, fill):
    return f'<path d="M{x} {y - s} Q{x} {y} {x + s} {y} Q{x} {y} {x} {y + s} Q{x} {y} {x - s} {y} Q{x} {y} {x} {y - s}Z" fill="#{fill}"/>'


# ---------------------------------------------------------------- 基础四款
def art_terracotta(t):
    """宣纸朱印：竖排文字行 + 朱砂方印 + 一枝梅。"""
    p = palette(t, "light")
    cols = "".join(f'<rect x="{x}" y="{y}" width="10" height="{h}" rx="5" fill="#{p["ink3"]}" opacity=".55"/>'
                   for x, y, h in [(470, 110, 300), (430, 110, 250), (390, 150, 220), (350, 110, 280)])
    blossoms = "".join(
        "".join(f'<circle cx="{x + 13 * math.cos(math.radians(a)):.0f}" cy="{y + 13 * math.sin(math.radians(a)):.0f}" r="11" fill="#{p["accent"]}" opacity=".85"/>'
                for a in range(0, 360, 72)) + f'<circle cx="{x}" cy="{y}" r="6" fill="#{GOLD}"/>'
        for x, y in [(206, 168), (150, 250), (262, 236), (118, 360)])
    return _svg(622, p["bg"], f'''
      <rect x="40" y="40" width="542" height="542" fill="none" stroke="#{p["line"]}" stroke-width="3"/>
      {cols}
      <path d="M60 520 C120 420 140 320 206 168 M150 330 C180 280 220 250 262 236 M132 420 C120 390 118 370 118 360"
            fill="none" stroke="#{p["ink"]}" stroke-width="9" stroke-linecap="round"/>
      {blossoms}
      <g transform="rotate(-4 430 480)">
        <rect x="360" y="410" width="140" height="140" rx="10" fill="#{p["accent"]}"/>
        <rect x="374" y="424" width="112" height="112" rx="4" fill="none" stroke="#{p["onAccent"]}" stroke-width="5"/>
        <text x="430" y="474" text-anchor="middle" font-family="serif" font-size="44" font-weight="700" fill="#{p["onAccent"]}">听</text>
        <text x="430" y="524" text-anchor="middle" font-family="serif" font-size="44" font-weight="700" fill="#{p["onAccent"]}">页</text>
      </g>''')


def art_moss(t):
    """竹影青瓷：青瓷梅瓶 + 竹竿竹叶影。"""
    p = palette(t, "light")
    leaves = "".join(f'<path d="M{x} {y} q{34 * d} -14 {70 * d} 6 q{-36 * d} 18 {-70 * d} -6z" fill="#{p["accent"]}" opacity=".55"/>'
                     for x, y, d in [(120, 150, 1), (120, 210, 1), (118, 300, -1), (500, 120, -1), (500, 190, -1), (502, 270, 1), (176, 96, 1)])
    return _svg(622, p["bg"], f'''
      <circle cx="311" cy="311" r="250" fill="#{p["surface2"]}"/>
      <g stroke="#{p["accent"]}" stroke-width="16" stroke-linecap="round" opacity=".45">
        <path d="M120 40v560M500 40v560"/></g>
      <g stroke="#{p["bg"]}" stroke-width="4"><path d="M110 170h20M110 330h20M110 480h20M490 150h20M490 300h20M490 460h20"/></g>
      {leaves}
      <path d="M281 150h60v18c0 18 70 40 70 150 0 120-60 180-60 200h-80c0-20-60-80-60-200 0-110 70-132 70-150z"
            fill="#{p["accentSoft"]}" stroke="#{p["accent"]}" stroke-width="8"/>
      <path d="M262 300q49 22 98 0M258 360q53 22 106 0" fill="none" stroke="#{p["accent"]}" stroke-width="5" opacity=".7"/>
      <path d="M286 150h50" stroke="#{p["ink"]}" stroke-width="10" stroke-linecap="round"/>
      <path d="M311 150c-10-50 30-80 60-90" fill="none" stroke="#{LEAF}" stroke-width="6" stroke-linecap="round"/>
      <path d="M371 60q30-6 40 18q-30 8-40-18z" fill="#{LEAF}"/>''')


def art_press(t):
    """墨白：一笔圆相（ensō）+ 墨点 + 钢笔尖。"""
    p = palette(t, "light")
    return _svg(622, p["bg"], f'''
      <path d="M430 150 C330 90 170 130 140 270 C110 420 260 520 380 470 C470 432 510 340 470 250"
            fill="none" stroke="#{p["ink"]}" stroke-width="44" stroke-linecap="round" opacity=".92"/>
      <path d="M470 250 l26 -40" stroke="#{p["ink"]}" stroke-width="16" stroke-linecap="round"/>
      <circle cx="520" cy="190" r="10" fill="#{p["ink"]}"/><circle cx="540" cy="160" r="5" fill="#{p["ink"]}"/>
      <g transform="rotate(35 311 311)">
        <path d="M311 210 l34 90 -34 120 -34 -120z" fill="#{p["surface"]}" stroke="#{p["ink"]}" stroke-width="7"/>
        <path d="M311 300v120" stroke="#{p["ink"]}" stroke-width="5"/>
        <circle cx="311" cy="300" r="9" fill="#{p["ink"]}"/>
        <rect x="285" y="150" width="52" height="64" rx="6" fill="#{p["ink"]}"/>
      </g>
      <path d="M80 560h462" stroke="#{p["line"]}" stroke-width="3"/>''')


def art_night(t):
    """夜读灯：琥珀台灯光锥照亮翻开的书 + 窗外弯月。"""
    p = palette(t, "dark")
    return _svg(622, p["bg"], f'''
      <rect x="360" y="60" width="190" height="200" rx="10" fill="#{p["surface2"]}" stroke="#{p["line"]}" stroke-width="6"/>
      <path d="M455 60v200M360 160h190" stroke="#{p["line"]}" stroke-width="5"/>
      <path d="M500 100a34 34 0 1 0 22 58a28 28 0 1 1 -22 -58z" fill="#{p["ink"]}"/>
      {_spark(400, 100, 10, p["ink2"])}{_spark(420, 210, 7, p["ink2"])}
      <path d="M200 205 L90 470 H430 Z" fill="#{p["accent"]}" opacity=".18"/>
      <path d="M200 205 L140 470 H380 Z" fill="#{p["accent"]}" opacity=".16"/>
      <path d="M110 540 L150 120 L230 170" fill="none" stroke="#{p["ink3"]}" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M160 160 l90 -50 50 70 -100 50z" fill="#{p["accent"]}"/>
      <circle cx="232" cy="196" r="14" fill="#FFF3D6"/>
      <ellipse cx="110" cy="548" rx="60" ry="14" fill="#{p["ink3"]}"/>
      <g transform="translate(0 10)">
        <path d="M170 470 q90 -40 140 0 q50 -40 140 0 v50 q-90 -30 -140 6 q-50 -36 -140 -6z" fill="#{p["ink"]}"/>
        <path d="M310 470v56" stroke="#{p["bg"]}" stroke-width="5"/>
        <path d="M200 480q40-14 90 0M200 498q40-14 90 0M330 480q40-14 90 0M330 498q40-14 90 0" stroke="#{p["ink3"]}" stroke-width="4" fill="none"/>
      </g>''')


# ---------------------------------------------------------------- 法式浪漫 · 饰框
def _frame(p, inner, ring2=GOLD):
    rays = "".join(
        f'<line x1="{311 + 250 * math.cos(math.radians(d)):.0f}" y1="{311 + 250 * math.sin(math.radians(d)):.0f}" '
        f'x2="{311 + 292 * math.cos(math.radians(d)):.0f}" y2="{311 + 292 * math.sin(math.radians(d)):.0f}"/>'
        for d in range(0, 360, 10))
    corners = (f'<g fill="none" stroke="#{p["accent"]}" stroke-width="3">'
               '<path d="M30 110 Q30 30 110 30"/><path d="M592 110 Q592 30 512 30"/>'
               '<path d="M30 512 Q30 592 110 592"/><path d="M592 512 Q592 592 512 592"/></g>'
               + "".join(f'<path d="M{x} {y - 9} l9 9 -9 9 -9 -9z" fill="#{ring2}"/>' for x, y in [(30, 30), (592, 30), (30, 592), (592, 592)]))
    return (_svg(622, p["bg"], f'<g stroke="#{p["line"]}" stroke-width="3">{rays}</g>'
                 f'<circle cx="311" cy="311" r="240" fill="#{p["surface"]}" stroke="#{p["accent"]}" stroke-width="3"/>'
                 f'<circle cx="311" cy="311" r="228" fill="none" stroke="#{ring2}" stroke-width="2"/>'
                 f'<clipPath id="c"><circle cx="311" cy="311" r="226"/></clipPath><g clip-path="url(#c)">{inner}</g>{corners}'))


def art_paperEdit(t):
    """吉维尼睡莲：池水涟漪 + 睡莲叶 + 粉紫睡莲 + 顶部紫藤垂花。"""
    p, lil = palette(t, "light"), t["art2"]
    pads = "".join(f'<path d="M{x} {y} m{r} 0 a{r} {r * .55} 0 1 1 -{r * .3:.0f} -{r * .5:.0f} L{x} {y}z" fill="#{c}" stroke="#{p["accent"]}" stroke-width="3"/>'
                   for x, y, r, c in [(190, 430, 70, "7FB59A"), (430, 470, 56, "93C3A6"), (450, 350, 40, "7FB59A"), (150, 330, 34, "93C3A6")])
    petals = "".join(f'<ellipse cx="311" cy="372" rx="16" ry="46" fill="#{c}" stroke="#{p["accent"]}" stroke-width="2" transform="rotate({a} 311 410)"/>'
                     for a, c in [(-70, "E9C9E6"), (-35, "D9B3E2"), (0, "F3DDF0"), (35, "D9B3E2"), (70, "E9C9E6")])
    wist = "".join("".join(f'<circle cx="{x + (k % 2) * 8 - 4}" cy="{80 + k * 18}" r="{10 - k}" fill="#{lil}" opacity="{1 - k * .08:.2f}"/>' for k in range(8))
                   for x in (150, 220, 300, 380, 460))
    ripples = "".join(f'<ellipse cx="311" cy="440" rx="{r}" ry="{r * .3:.0f}" fill="none" stroke="#{p["accent"]}" stroke-width="2" opacity=".35"/>' for r in (120, 170, 220))
    return _frame(p, f'''
      <rect x="0" y="230" width="622" height="400" fill="#{p["surface2"]}"/>
      {ripples}
      <path d="M80 70 Q311 20 542 70" stroke="#{LEAF}" stroke-width="8" fill="none"/>
      {wist}{pads}{petals}
      <circle cx="311" cy="408" r="12" fill="#{GOLD}"/>''')


def art_distantPeaks(t):
    """香榭香氛：切面香水瓶 + 气囊喷头 + 缎带 + 玫瑰花瓣。"""
    p, amber = palette(t, "light"), t["art2"]
    petals = "".join(f'<path d="M{x} {y} q14 -22 28 0 q-14 18 -28 0z" fill="#{p["accent"]}" opacity=".7" transform="rotate({r} {x} {y})"/>'
                     for x, y, r in [(150, 460, 20), (470, 440, -30), (420, 520, 10), (190, 180, -15), (460, 200, 40)])
    return _frame(p, f'''
      <ellipse cx="311" cy="520" rx="200" ry="34" fill="#{p["surface2"]}"/>
      <path d="M220 280 L402 280 L432 330 L432 470 Q432 510 392 510 L230 510 Q190 510 190 470 L190 330Z"
            fill="#{amber}" stroke="#{p["accent"]}" stroke-width="6"/>
      <path d="M230 300 L250 490 M392 300 L372 490 M190 340 H432" stroke="#FFF6EA" stroke-width="4" opacity=".55"/>
      <path d="M250 320 l20 0 -6 150 -14 0z" fill="#FFF6EA" opacity=".35"/>
      <rect x="282" y="240" width="58" height="42" rx="6" fill="#{GOLD}" stroke="#{p["accent"]}" stroke-width="5"/>
      <rect x="292" y="206" width="38" height="36" rx="4" fill="#{GOLD}" stroke="#{p["accent"]}" stroke-width="5"/>
      <path d="M330 222 C380 222 400 190 430 170" fill="none" stroke="#{p["accent"]}" stroke-width="6"/>
      <ellipse cx="452" cy="150" rx="34" ry="44" fill="#{p["accent"]}" transform="rotate(30 452 150)"/>
      <path d="M190 360 C150 380 150 420 200 430 M432 360 C480 380 470 430 420 430" fill="none" stroke="#{p["accent"]}" stroke-width="10" stroke-linecap="round"/>
      <path d="M311 330 c-30 -26 -60 10 -30 30 l30 24 30 -24 c30 -20 0 -56 -30 -30z" fill="#{p["accent"]}" opacity=".85"/>
      {petals}''')


def art_swissGrid(t):
    """蔚蓝海岸：条纹遮阳伞 + 海浪 + 柠檬 + 太阳。"""
    p, lemon = palette(t, "light"), t["art2"]
    canopy = "".join(f'<path d="M311 170 L{140 + i * 57} 300 Q{168 + i * 57} 280 {197 + i * 57} 300Z" fill="#{"FFFFFF" if i % 2 else p["accent"]}" stroke="#{p["accent"]}" stroke-width="3"/>' for i in range(6))
    waves = "".join(f'<path d="M60 {y} q30 -18 60 0 t60 0 t60 0 t60 0 t60 0 t60 0 t60 0 t60 0" fill="none" stroke="#{c}" stroke-width="8" stroke-linecap="round"/>'
                    for y, c in [(420, p["accent"]), (460, "5BA6D6"), (500, p["accent"])])
    return _frame(p, f'''
      <rect x="0" y="0" width="622" height="400" fill="#{p["surface2"]}"/>
      <circle cx="460" cy="150" r="50" fill="#{lemon}"/>
      <rect x="0" y="400" width="622" height="230" fill="#9CCBE8"/>
      {waves}
      <path d="M311 170 V400" stroke="#{p["ink"]}" stroke-width="8"/>
      {canopy}
      <ellipse cx="210" cy="476" rx="46" ry="36" fill="#{lemon}" stroke="#{p["ink"]}" stroke-width="5"/>
      <path d="M252 466 q30 -40 60 -20 q-20 30 -60 20z" fill="#{LEAF}"/>
      <path d="M184 466 q26 -12 52 0" stroke="#FFF6C8" stroke-width="5" fill="none"/>''')


def art_soundField(t):
    """歌剧魅影：两侧绯红丝绒幕 + 香槟水晶吊灯 + 半脸面具。"""
    p, red = palette(t, "dark"), t["art2"]
    drops = "".join(f'<path d="M{x} {y} l7 12 -7 12 -7 -12z" fill="#{p["accent"]}"/>' for x, y in
                    [(231, 280), (261, 300), (291, 312), (331, 312), (361, 300), (391, 280), (311, 330)])
    arms = "".join(f'<path d="M311 230 Q{x} 230 {x} 270" fill="none" stroke="#{p["accent"]}" stroke-width="5"/><circle cx="{x}" cy="{276}" r="6" fill="#FFF3D6"/>' for x in (231, 271, 351, 391))
    return _frame(p, f'''
      <path d="M311 80 V200" stroke="#{p["accent"]}" stroke-width="4"/>
      <circle cx="311" cy="215" r="22" fill="#{p["accent"]}"/>
      {arms}{drops}
      <path d="M0 60 Q170 220 140 620 H0Z M622 60 Q452 220 482 620 H622Z" fill="#{red}"/>
      <path d="M70 90 Q150 240 120 620 M552 90 Q472 240 502 620" stroke="#7A1426" stroke-width="10" fill="none"/>
      <path d="M0 60 Q311 140 622 60 V0 H0Z" fill="#{red}"/>
      <path d="M40 92 q30 30 60 0 t60 0 t60 0 t60 0 t60 0 t60 0 t60 0 t60 0 t60 0" fill="none" stroke="#{p["accent"]}" stroke-width="4"/>
      <path d="M311 380 C360 380 420 390 430 440 C430 490 380 520 340 500 C320 490 311 470 311 450Z" fill="#{p["ink"]}" stroke="#{p["accent"]}" stroke-width="5"/>
      <ellipse cx="370" cy="440" rx="22" ry="12" fill="#{p["bg"]}"/>''', ring2=p["accent"])


# ---------------------------------------------------------------- 法式贴纸 · 硬描边
def _sticker(t, mode, inner):
    s = t["sticker"]
    sky = s["sky"][0 if mode == "light" else 1]
    return _svg(622, sky, inner, rx=96)


def art_parisLove(t):
    """蒙马特画室：调色盘（三色颜料）+ 画笔 + 红贝雷帽 + 画架小画布。"""
    p, s = palette(t, "light"), t["sticker"]
    ink, sec, ter = s["ink"], s["secondary"][0], s["tertiary"][0]
    blobs = "".join(f'<circle cx="{x}" cy="{y}" r="26" fill="#{c}" stroke="#{ink}" stroke-width="5"/>'
                    for x, y, c in [(200, 380, p["accent"]), (260, 330, sec), (340, 320, ter), (410, 350, "6FB37A"), (440, 420, "FFFFFF")])
    return _sticker(t, "light", f'''
      <g transform="translate(0 10)">
        <rect x="370" y="70" width="180" height="140" rx="8" fill="#FFFAF3" stroke="#{ink}" stroke-width="7"/>
        <path d="M390 180 q40 -70 80 -20 t60 -30" fill="none" stroke="#{sec}" stroke-width="10" stroke-linecap="round"/>
        <circle cx="500" cy="110" r="16" fill="#{ter}"/>
        <path d="M400 210 l-30 110 M520 210 l30 110 M460 210 v120" stroke="#{ink}" stroke-width="7" stroke-linecap="round"/>
      </g>
      <path d="M90 170 Q180 70 290 150 Q300 190 260 200 Q170 210 100 205 Q70 195 90 170Z" fill="#{p["accent"]}" stroke="#{ink}" stroke-width="8"/>
      <path d="M180 102 q4 -24 14 -26" stroke="#{ink}" stroke-width="7" stroke-linecap="round" fill="none"/>
      <path d="M318 290 c-170 -20 -230 80 -180 170 c40 70 140 80 220 70 c40 -6 40 -40 10 -50 c-30 -10 -20 -50 20 -40 c60 14 110 -10 100 -60 c-10 -60 -80 -86 -170 -90z"
            fill="#F3D9A8" stroke="#{ink}" stroke-width="9" transform="translate(8 10)" opacity=".9"/>
      <path d="M318 290 c-170 -20 -230 80 -180 170 c40 70 140 80 220 70 c40 -6 40 -40 10 -50 c-30 -10 -20 -50 20 -40 c60 14 110 -10 100 -60 c-10 -60 -80 -86 -170 -90z"
            fill="#F7E4BE" stroke="#{ink}" stroke-width="9"/>
      <ellipse cx="300" cy="470" rx="24" ry="18" fill="#{s["sky"][0]}" stroke="#{ink}" stroke-width="6"/>
      {blobs}
      <g transform="rotate(-38 420 520)">
        <rect x="300" y="508" width="200" height="16" rx="8" fill="#{sec}" stroke="#{ink}" stroke-width="6"/>
        <rect x="490" y="504" width="30" height="24" fill="#C9C9C9" stroke="#{ink}" stroke-width="6"/>
        <path d="M520 504 q40 12 0 24z" fill="#{p["accent"]}" stroke="#{ink}" stroke-width="6"/>
      </g>
      {_spark(110, 300, 18, ter)}{_spark(540, 470, 16, sec)}''')


def art_leftBankCafe(t):
    """晨间面包坊：交叉法棍 + 可颂 + 草莓挞 + 麦穗。"""
    p, s = palette(t, "light"), t["sticker"]
    ink, red, gold = s["ink"], s["secondary"][0], s["tertiary"][0]
    scores = "".join(f'<path d="M{x} -10 q14 10 28 0" stroke="#{ink}" stroke-width="5" fill="none"/>' for x in range(-150, 150, 50))
    wheat = "".join(f'<ellipse cx="{6 if k % 2 else -6}" cy="{-k * 22}" rx="8" ry="15" fill="#{gold}" stroke="#{ink}" stroke-width="4" transform="rotate({20 if k % 2 else -20} {6 if k % 2 else -6} {-k * 22})"/>' for k in range(6))
    straw = "".join(f'<path d="M{x} {y} q-18 -4 -14 18 q8 20 14 20 q6 0 14 -20 q4 -22 -14 -18z" fill="#{red}" stroke="#{ink}" stroke-width="4"/>' for x, y in [(400, 380), (440, 372), (480, 382), (420, 400), (462, 402)])
    return _sticker(t, "light", f'''
      <g transform="translate(311 210) rotate(-22)"><rect x="-200" y="-30" width="400" height="60" rx="30" fill="#D99A4E" stroke="#{ink}" stroke-width="8"/>{scores}</g>
      <g transform="translate(311 230) rotate(18)"><rect x="-190" y="-28" width="380" height="56" rx="28" fill="#E3AA5E" stroke="#{ink}" stroke-width="8"/>{scores}</g>
      <g transform="translate(120 140)">{wheat}<path d="M0 0 v-130" stroke="#{ink}" stroke-width="4"/></g>
      <path d="M90 470 c-10 -80 60 -120 110 -80 c40 -40 120 -10 110 60 c40 10 50 60 10 80 c-60 30 -200 30 -230 -60z" fill="#E8A74B" stroke="#{ink}" stroke-width="8"/>
      <path d="m140 430 30 70 m30 -96 20 96 m40 -80 -10 80" stroke="#C07A32" stroke-width="7" fill="none"/>
      <ellipse cx="440" cy="440" rx="120" ry="34" fill="#{p["accentSoft"]}" stroke="#{ink}" stroke-width="8"/>
      <path d="M320 440 v40 q120 50 240 0 v-40" fill="#E3AA5E" stroke="#{ink}" stroke-width="8"/>
      <ellipse cx="440" cy="400" rx="100" ry="30" fill="#FFF3D6" stroke="#{ink}" stroke-width="6"/>
      {straw}
      {_spark(540, 110, 18, red)}{_spark(80, 330, 14, gold)}''')


def art_seineNight(t):
    """国庆烟火：铁塔剪影 + 三色烟火绽放 + 星点。"""
    p, s = palette(t, "dark"), t["sticker"]
    ink = s["ink"]

    def burst(cx, cy, r, c):
        rays = "".join(f'<line x1="{cx + r * .3 * math.cos(math.radians(a)):.0f}" y1="{cy + r * .3 * math.sin(math.radians(a)):.0f}" '
                       f'x2="{cx + r * math.cos(math.radians(a)):.0f}" y2="{cy + r * math.sin(math.radians(a)):.0f}"/>' for a in range(0, 360, 20))
        dots = "".join(f'<circle cx="{cx + r * 1.15 * math.cos(math.radians(a)):.0f}" cy="{cy + r * 1.15 * math.sin(math.radians(a)):.0f}" r="5" fill="#{c}"/>' for a in range(10, 360, 40))
        return f'<g stroke="#{c}" stroke-width="7" stroke-linecap="round">{rays}</g>{dots}'
    stars = "".join(f'<circle cx="{x}" cy="{y}" r="3.5" fill="#{ink}" opacity=".8"/>' for x, y in [(60, 300), (560, 330), (90, 60), (520, 560), (100, 520)])
    return _sticker(t, "dark", f'''
      {stars}
      {burst(160, 170, 100, s["secondary"][0])}{burst(450, 150, 90, s["tertiary"][0])}{burst(470, 360, 60, p["accent"])}
      <circle cx="160" cy="170" r="16" fill="#{ink}"/><circle cx="450" cy="150" r="14" fill="#{ink}"/>
      <g transform="translate(14 12)" opacity=".5"><path d="M311 200 L290 330 L260 450 L220 590 H290 Q311 520 332 590 H402 L362 450 L332 330Z" fill="#000"/></g>
      <path d="M311 200 L290 330 L260 450 L220 590 H290 Q311 520 332 590 H402 L362 450 L332 330Z" fill="#{p["accent"]}" stroke="#{ink}" stroke-width="7" stroke-linejoin="round"/>
      <path d="M275 330 H347 M246 450 H376" stroke="#{ink}" stroke-width="9" stroke-linecap="round"/>
      <path d="M300 370 L322 410 M322 370 L300 410 M280 490 L342 560 M342 490 L280 560" stroke="#{ink}" stroke-width="4" opacity=".7"/>
      <path d="M311 200 V170" stroke="#{ink}" stroke-width="6" stroke-linecap="round"/>''')


def art_provenceHoliday(t):
    """诺曼底海风：红白灯塔 + 海浪 + 帆船 + 海鸥 + 海魂衫条纹沙滩。"""
    p, s = palette(t, "light"), t["sticker"]
    ink, red, sand = s["ink"], s["secondary"][0], s["tertiary"][0]
    stripes = "".join(f'<rect x="0" y="{540 + i * 20}" width="622" height="10" fill="#{p["accent"]}" opacity=".85"/>' for i in range(4))
    return _sticker(t, "light", f'''
      <circle cx="140" cy="130" r="56" fill="#{sand}" stroke="#{ink}" stroke-width="6"/>
      <path d="M380 120 q16 -16 32 0 q16 -16 32 0 M470 190 q12 -12 24 0 q12 -12 24 0" fill="none" stroke="#{ink}" stroke-width="6" stroke-linecap="round"/>
      <rect x="0" y="380" width="622" height="160" fill="#{p["accent"]}" opacity=".55"/>
      <path d="M0 390 q40 -24 80 0 t80 0 t80 0 t80 0 t80 0 t80 0 t80 0 t80 0" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round"/>
      <path d="M0 470 q40 -24 80 0 t80 0 t80 0 t80 0 t80 0 t80 0 t80 0 t80 0" fill="none" stroke="#FFFFFF" stroke-width="7" stroke-linecap="round" opacity=".8"/>
      <rect x="0" y="530" width="622" height="92" fill="#{sand}"/>
      {stripes}
      <path d="M150 330 L230 330 L210 250 L170 250Z" fill="#FFFFFF" stroke="#{ink}" stroke-width="7"/>
      <path d="M100 330 h180 l-30 40 h-120z" fill="#{red}" stroke="#{ink}" stroke-width="7"/>
      <path d="M190 330 V200" stroke="#{ink}" stroke-width="6"/>
      <g>
        <path d="M400 520 L430 200 L480 520Z" fill="#FFFFFF" stroke="#{ink}" stroke-width="8"/>
        <path d="M418 330 L450 330 L456 400 L412 400Z M408 450 L466 450 L472 520 L402 520Z" fill="#{red}"/>
        <path d="M400 520 L430 200 L480 520Z" fill="none" stroke="#{ink}" stroke-width="8" stroke-linejoin="round"/>
        <rect x="410" y="160" width="42" height="44" rx="4" fill="#{sand}" stroke="#{ink}" stroke-width="7"/>
        <path d="M402 160 l29 -30 29 30z" fill="#{red}" stroke="#{ink}" stroke-width="7" stroke-linejoin="round"/>
        <path d="M452 180 L570 140 L570 220Z" fill="#{sand}" opacity=".55"/>
      </g>''')


# ---------------------------------------------------------------- 漫画 · 分镜
def _halftone(c, x0, y0, cols, rows, gap=16, r=3):
    return "".join(f'<circle cx="{x0 + i * gap}" cy="{y0 + j * gap}" r="{r}" fill="#{c}"/>' for j in range(rows) for i in range(cols))


def _txt(x, y, s, size, fill, stroke=None):
    st = f' stroke="#{stroke}" stroke-width="5" paint-order="stroke"' if stroke else ""
    return f'<text x="{x}" y="{y}" text-anchor="middle" font-family="sans-serif" font-size="{size}" font-weight="900" fill="#{fill}"{st}>{s}</text>'


def art_mangaShonen(t):
    """机甲出击：护目镜机甲头 + 警示斜纹 + 推进尾焰 + 速度线 + ガシャン!"""
    p = palette(t, "light")
    speed = "".join(f'<line x1="0" y1="{20 + i * 22}" x2="{60 + (i % 3) * 20}" y2="{20 + i * 22}"/>' for i in range(10))
    hazard = "".join(f'<path d="M{x} 212 l16 0 -16 28 -16 0z" fill="#{p["accent"]}"/>' for x in range(0, 260, 32))
    return _svg(240, p["bg"], f'''
      <g stroke="#{p["ink"]}" stroke-width="3" opacity=".35">{speed}</g>
      <rect x="0" y="212" width="240" height="28" fill="#{p["ink"]}"/>{hazard}
      <path d="M78 150 q-10 40 10 60 q10 -20 20 -10 q10 -30 -30 -50z" fill="#{p["accent"]}"/>
      <path d="M70 70 L120 40 L170 70 L176 140 L150 170 H90 L64 140Z" fill="#{p["surface2"]}" stroke="#{p["ink"]}" stroke-width="6" stroke-linejoin="round"/>
      <path d="M120 40 V20 M108 24 h24" stroke="#{p["ink"]}" stroke-width="6" stroke-linecap="round"/>
      <path d="M78 96 H162 L154 120 H86Z" fill="#{p["accent"]}" stroke="#{p["ink"]}" stroke-width="5"/>
      <path d="M96 106 h48" stroke="#FFFFFF" stroke-width="4" stroke-linecap="round"/>
      <path d="M96 140 h48 M100 152 h40" stroke="#{p["ink"]}" stroke-width="4"/>
      {_txt(178, 36, "ガシャン!", 21, p["accent"], p["ink"])}''')


def art_mangaShojo(t):
    """魔法少女：星形魔杖 + 缎带 + 变身光环 + 薄荷星屑 + キラリン♪"""
    p, mint = palette(t, "light"), t["art2"]
    return _svg(240, p["bg"], f'''
      <g opacity=".5">{_halftone(p["accent"], 180, 150, 4, 5, 14, 2.6)}</g>
      <circle cx="120" cy="96" r="70" fill="none" stroke="#{mint}" stroke-width="4" stroke-dasharray="6 8"/>
      <circle cx="120" cy="96" r="56" fill="#{p["surface2"]}"/>
      <path d="M120 120 L60 220" stroke="#{p["ink"]}" stroke-width="12" stroke-linecap="round"/>
      <path d="M120 120 L60 220" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round"/>
      <polygon points="{_poly(120, 92, 5, 44, 20, -90)}" fill="#{p["accent"]}" stroke="#{p["ink"]}" stroke-width="5" stroke-linejoin="round"/>
      <path d="M100 136 q-30 6 -40 -10 q20 -4 40 10z M100 136 q-10 26 -30 30 q4 -20 30 -30z" fill="#{mint}" stroke="#{p["ink"]}" stroke-width="4"/>
      {_spark(36, 40, 12, mint)}{_spark(206, 36, 10, p["accent"])}{_spark(200, 120, 8, mint)}{_spark(30, 130, 7, p["accent"])}
      {_txt(170, 210, "キラリン♪", 22, p["accent"], "FFFFFF")}''')


def art_mangaNoir(t):
    """赛博霓虹：雨线 + 霓虹框对话气泡 + 故障错位条 + ザザッ…"""
    p, mag = palette(t, "dark"), t["art2"]
    rain = "".join(f'<line x1="{x}" y1="{y}" x2="{x - 8}" y2="{y + 26}"/>' for x, y in
                   [(20, 10), (60, 70), (110, 20), (160, 160), (210, 40), (40, 180), (230, 200), (190, 110), (90, 200)])
    glitch = "".join(f'<rect x="{x}" y="{y}" width="{w}" height="6" fill="#{c}"/>' for x, y, w, c in
                     [(30, 156, 70, p["accent"]), (110, 168, 90, mag), (50, 180, 40, mag), (150, 144, 50, p["accent"])])
    return _svg(240, p["bg"], f'''
      <g stroke="#{p["ink3"]}" stroke-width="2" opacity=".5">{rain}</g>
      <path d="M26 30 H214 V124 H118 L92 150 L96 124 H26Z" fill="#{p["surface"]}" stroke="#{mag}" stroke-width="5" transform="translate(4 4)"/>
      <path d="M26 30 H214 V124 H118 L92 150 L96 124 H26Z" fill="#{p["surface"]}" stroke="#{p["accent"]}" stroke-width="5"/>
      {_txt(120, 90, "ザザッ…", 30, p["accent"])}
      <text x="123" y="92" text-anchor="middle" font-family="sans-serif" font-size="30" font-weight="900" fill="#{mag}" opacity=".45">ザザッ…</text>
      {glitch}
      <path d="M20 220 H120 M140 220 H220" stroke="#{p["accent"]}" stroke-width="4"/>
      <circle cx="130" cy="220" r="5" fill="#{mag}"/>''')


def art_mangaPop(t):
    """四格日常：四格分镜（茶杯 / 猫脸 / 太阳 / 爱心）+ ほっこり"""
    p, sun = palette(t, "light"), t["art2"]
    ink = p["ink"]
    return _svg(240, p["bg"], f'''
      <g fill="#{p["surface"]}" stroke="#{ink}" stroke-width="5">
        <rect x="14" y="14" width="100" height="100"/><rect x="126" y="14" width="100" height="100"/>
        <rect x="14" y="126" width="100" height="100"/><rect x="126" y="126" width="100" height="100"/></g>
      <path d="M40 60 h48 v20 q0 20 -24 20 q-24 0 -24 -20z" fill="#{p["accentSoft"]}" stroke="#{ink}" stroke-width="4"/>
      <path d="M88 66 q14 0 14 10 q0 10 -14 10" fill="none" stroke="#{ink}" stroke-width="4"/>
      <path d="M54 50 q4 -8 0 -16 M70 50 q4 -8 0 -16" stroke="#{ink}" stroke-width="3" fill="none" stroke-linecap="round"/>
      <path d="M146 50 l8 -18 12 14 h20 l12 -14 8 18 v30 q0 20 -30 20 q-30 0 -30 -20z" fill="#{sun}" stroke="#{ink}" stroke-width="4"/>
      <path d="M162 68 q4 -4 8 0 M186 68 q4 -4 8 0 M172 80 q4 4 8 0 q4 4 8 0" stroke="#{ink}" stroke-width="3" fill="none" stroke-linecap="round"/>
      <circle cx="64" cy="176" r="22" fill="#{sun}" stroke="#{ink}" stroke-width="4"/>
      <g stroke="#{ink}" stroke-width="4" stroke-linecap="round">{"".join(f'<line x1="{64 + 30 * math.cos(math.radians(a)):.0f}" y1="{176 + 30 * math.sin(math.radians(a)):.0f}" x2="{64 + 40 * math.cos(math.radians(a)):.0f}" y2="{176 + 40 * math.sin(math.radians(a)):.0f}"/>' for a in range(0, 360, 45))}</g>
      <path d="M176 208 C150 188 140 172 150 160 C158 150 170 154 176 164 C182 154 194 150 202 160 C212 172 202 188 176 208Z" fill="#{p["accent"]}" stroke="#{ink}" stroke-width="4"/>
      {_txt(176, 146, "ほっこり", 15, ink)}''')


ART_FUNCS = {t["raw"]: globals()[f"art_{t['raw']}"] for t in THEMES}


def render(raw):
    return ART_FUNCS[raw](BY_RAW[raw])


if __name__ == "__main__":
    out = Path(__file__).parent / "art"
    out.mkdir(exist_ok=True)
    for t in THEMES:
        (out / f"Edition-{t['raw']}.svg").write_text(render(t["raw"]), encoding="utf-8")
    print(f"wrote {len(THEMES)} svgs")
