# -*- coding: utf-8 -*-
"""v38 重设计插画：为 12 套主题生成 Edition-<rawValue> 的 SVG 母版。
浪漫主义四款为 622x622 带饰框；法式贴纸四款为 622x622 圆角场景；漫画四款为 240x240 分镜。"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from spec import THEMES, palette, GOLD, LEAF

BY_RAW = {t["raw"]: t for t in THEMES}


def _rays(c, w=5, op=1.0):
    """从中心向外的放射发丝线（浪漫主义画框）。"""
    lines = []
    cx = cy = 311
    import math
    for deg in range(0, 360, 15):
        a = math.radians(deg)
        r1, r2 = 250, 292
        x1, y1 = cx + r1 * math.cos(a), cy + r1 * math.sin(a)
        x2, y2 = cx + r2 * math.cos(a), cy + r2 * math.sin(a)
        lines.append(f'<line x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}"/>')
    return f'<g stroke="#{c}" stroke-width="{w}" opacity="{op}">' + "".join(lines) + "</g>"


def _corners(c_ink, c_dot, w=2.5):
    return (f'<g fill="none" stroke="#{c_ink}" stroke-width="{w}" opacity="0.85">'
            '<path d="M34 96 Q34 34 96 34"/><path d="M588 96 Q588 34 526 34"/>'
            '<path d="M34 526 Q34 588 96 588"/><path d="M588 526 Q588 588 526 588"/></g>'
            f'<g fill="#{c_dot}"><circle cx="34" cy="34" r="5"/><circle cx="588" cy="34" r="5"/>'
            '<circle cx="34" cy="588" r="5"/><circle cx="588" cy="588" r="5"/></g>')


def _frame(p, inner):
    """浪漫主义画框：底 + 放射线 + 双环 + 四角卷草。"""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 622 622" width="622" height="622">'
            f'<rect width="622" height="622" fill="#{p["bg"]}"/>'
            f'{_rays(p["line"])}'
            f'<circle cx="311" cy="311" r="238" fill="none" stroke="#{p["accent"]}" stroke-width="3"/>'
            f'<circle cx="311" cy="311" r="226" fill="none" stroke="#{GOLD}" stroke-width="2"/>'
            f'{inner}'
            f'{_corners(p["accent"], GOLD)}'
            '</svg>')


def art_paperEdit(t):
    """火漆玫瑰徽章：锯齿火漆圆章 + 金环 + 玫瑰，配橄榄叶。"""
    p = palette(t, "light")
    petals = "".join(
        f'<ellipse cx="311" cy="252" rx="34" ry="66" fill="#{p["accent"]}" opacity="{1 if n % 2 == 0 else .82}" transform="rotate({n * 60} 311 311)"/>'
        for n in range(6))
    seal = "".join(
        f'<circle cx="{311 + 208 * __import__("math").cos(__import__("math").radians(a)):.0f}" '
        f'cy="{311 + 208 * __import__("math").sin(__import__("math").radians(a)):.0f}" r="13" fill="#{p["accent"]}"/>'
        for a in range(0, 360, 15))
    return _frame(p, f'''
      {seal}
      <circle cx="311" cy="311" r="196" fill="none" stroke="#{p["accent"]}" stroke-width="6" opacity="0.9"/>
      {petals}
      <g fill="#{p["accent"]}" opacity="0.92">
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(30 311 311)"/>
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(90 311 311)"/>
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(150 311 311)"/>
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(210 311 311)"/>
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(270 311 311)"/>
        <ellipse cx="311" cy="272" rx="22" ry="46" transform="rotate(330 311 311)"/>
      </g>
      <circle cx="311" cy="311" r="26" fill="#{GOLD}"/>
      <circle cx="311" cy="311" r="12" fill="#{p["accent"]}"/>
      <g fill="#{LEAF}">
        <ellipse cx="150" cy="430" rx="36" ry="15" transform="rotate(-40 150 430)"/>
        <ellipse cx="116" cy="462" rx="29" ry="12" transform="rotate(-58 116 462)"/>
        <ellipse cx="472" cy="430" rx="36" ry="15" transform="rotate(40 472 430)"/>
        <ellipse cx="506" cy="462" rx="29" ry="12" transform="rotate(58 506 462)"/>
      </g>''')


def art_distantPeaks(t):
    """描金鸢尾钥匙：鸢尾花瓣形钥匙环 + 钥杆 + 齿，背景放射金芒。"""
    p = palette(t, "light")
    rays = "".join(
        f'<line x1="311" y1="311" x2="{311 + 300 * __import__("math").cos(__import__("math").radians(a)):.0f}" '
        f'y2="{311 + 300 * __import__("math").sin(__import__("math").radians(a)):.0f}"/>'
        for a in range(0, 360, 30))
    return _frame(p, f'''
      <g stroke="#{GOLD}" stroke-width="4" opacity="0.55">{rays}</g>
      <circle cx="311" cy="311" r="150" fill="#{p["surface"]}" stroke="#{GOLD}" stroke-width="3"/>
      <g stroke="#{GOLD}" stroke-width="10" stroke-linecap="round">
        <path d="M311 176 v250"/>
        <path d="M311 386 h52"/><path d="M311 426 h38"/>
      </g>
      <g fill="#{GOLD}" stroke="#{p["accent"]}" stroke-width="5">
        <path d="M311 168 C338 210 338 262 311 288 C284 262 284 210 311 168 Z"/>
        <path d="M262 214 C296 232 312 274 300 306 C266 292 252 246 262 214 Z"/>
        <path d="M360 214 C326 232 310 274 322 306 C356 292 370 246 360 214 Z"/>
      </g>
      <circle cx="311" cy="252" r="17" fill="#{p["surface"]}" stroke="#{p["accent"]}" stroke-width="5"/>''')


def art_swissGrid(t):
    """纸雕河桥：分层波浪 + 拱桥剪影 + 金色日轮，瑞士网格刻度。"""
    p = palette(t, "light")
    waves = ""
    for i, (y, c, w) in enumerate([(348, p["accent"], 11), (400, "6E8CBC", 8),
                                    (452, p["accent"], 11), (504, "6E8CBC", 8), (556, p["accent"], 11)]):
        waves += (f'<path d="M-10 {y} Q29 {y-24} 68 {y} T146 {y} T224 {y} T302 {y} T380 {y} T458 {y} T536 {y} T614 {y} T692 {y}" '
                  f'fill="none" stroke="#{c}" stroke-width="{w}" stroke-linecap="round"/>')
    ticks = "".join(f'<line x1="{x}" y1="26" x2="{x}" y2="40" stroke="#{p["accent"]}" stroke-width="3"/>'
                    for x in range(60, 622, 60))
    return _frame(p, f'''
      {ticks}
      <circle cx="311" cy="311" r="238" fill="none" stroke="#{p["accent"]}" stroke-width="0"/>
      <circle cx="428" cy="168" r="64" fill="#{GOLD}"/>
      <circle cx="444" cy="152" r="40" fill="#{p["surface2"]}" opacity="0.55"/>
      {waves}
      <g stroke="#{p["accent"]}" stroke-width="9" fill="none" stroke-linecap="round">
        <path d="M120 356 Q311 208 502 356"/>
        <path d="M170 356 V318 M250 356 V272 M311 356 V252 M372 356 V272 M452 356 V318" stroke-width="6"/>
        <path d="M104 356 H518"/>
      </g>
      <circle cx="311" cy="311" r="238" fill="none" stroke="#{p["accent"]}" stroke-width="3"/>
      <circle cx="311" cy="311" r="226" fill="none" stroke="#{GOLD}" stroke-width="2"/>''')


def art_soundField(t):
    """弯月睡猫：烛金新月 + 蜷睡猫剪影 + 四角星，靛黑夜空。"""
    p = palette(t, "dark")
    stars = "".join(
        f'<path d="M{x} {y} l{s*0.28:.1f} {s*0.72:.1f} {s*0.72:.1f} {s*0.28:.1f} -{s*0.72:.1f} {s*0.28:.1f} -{s*0.28:.1f} {s*0.72:.1f} -{s*0.72:.1f} -{s*0.28:.1f} -{s*0.28:.1f} -{s*0.72:.1f} {s*0.72:.1f} -{s*0.28:.1f} Z" fill="#{p["accent"]}"/>'
        for x, y, s in [(110, 96, 22), (516, 84, 18), (544, 296, 15), (84, 416, 18), (486, 496, 20), (306, 74, 13)])
    return _frame(p, f'''
      {stars}
      <circle cx="331" cy="286" r="128" fill="#{p["accent"]}"/>
      <circle cx="386" cy="258" r="128" fill="#{p["bg"]}"/>
      <g fill="#{p["surface2"]}">
        <ellipse cx="300" cy="330" rx="74" ry="44"/>
        <circle cx="238" cy="312" r="30"/>
        <path d="M220 292 l-6 -22 20 10 z"/><path d="M244 286 l4 -24 14 16 z"/>
        <path d="M366 342 q34 10 22 34 q-26 12 -34 -8 z"/>
      </g>
      <g fill="none" stroke="#{p["accent"]}" stroke-width="2" opacity="0.6">
        <path d="M232 306 q6 6 12 0"/><path d="M248 306 q6 6 12 0"/>
      </g>''')


def _sticker_canvas(sky):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="622" height="622" viewBox="0 0 622 622">'
            f'<rect width="622" height="622" rx="96" fill="#{sky}"/>')


def art_parisLove(t):
    """情书与火漆：奶油信封 + 玫瑰火漆 + 邮票 + 鸢尾，蜜桃粉底。"""
    p = palette(t, "light")
    s = t["sticker"]
    dots = "".join(f'<circle cx="{x}" cy="{y}" r="5" fill="#FFFFFF" opacity=".35"/>'
                   for x, y in [(72, 300), (108, 300), (144, 300), (478, 82), (514, 82), (550, 82), (80, 520), (116, 520)])
    return _sticker_canvas(s["sky"][0]) + f'''
      {dots}
      <path d="M311 64 342 112l52 16-52 24-31 51-24-51-52-24 52-16z" fill="#{s["tertiary"][0]}" stroke="#{s["ink"]}" stroke-width="5"/>
      <g stroke="#{s["secondary"][0]}" stroke-width="11" stroke-linecap="round" stroke-linejoin="round" fill="none">
        <path d="M428 128v40m-18 0h36m-14 0c0 100-32 169-81 250h136c-49-81-81-150-81-250m-43 170h88m-106 66h126m-105 28c8-48 72-48 80 0"/>
      </g>
      <g transform="translate(0 26)">
        <path d="M84 408Q198 359 311 447Q424 359 538 408v167q-114-45-227 35-113-80-227-35z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="8" transform="translate(9 10)"/>
        <path d="M84 408Q198 359 311 447Q424 359 538 408v167q-114-45-227 35-113-80-227-35z" fill="#FFF9F3" stroke="#{s["ink"]}" stroke-width="9"/>
        <path d="M107 431q96-31 184 42v109q-88-49-184-25z" fill="#{p["surface2"]}"/>
        <path d="M331 473q88-73 184-42v126q-96-24-184 25z" fill="#{p["accentSoft"]}"/>
        <path d="M311 447v163" stroke="#{s["ink"]}" stroke-width="6"/>
        <path d="M272 512c-31-23-53 16-21 42l32 23 23-29c25-31-2-58-34-36z" fill="#{p["accent"]}" stroke="#{s["ink"]}" stroke-width="5"/>
      </g>
      <g transform="rotate(6 500 150)">
        <rect x="438" y="104" width="124" height="92" rx="10" fill="#FFF9F3" stroke="#{s["ink"]}" stroke-width="6"/>
        <path d="M500 132c-18-14-31 10-13 25l13 10 12-14c15-18-1-32-12-21z" fill="#{p["accent"]}"/>
        <path d="M452 178h96M452 162h96" stroke="#{s["secondary"][0]}" stroke-width="5" stroke-linecap="round" opacity=".7"/>
      </g>
      <path d="M128 176c-51-38-88 29-35 67l47 35 34-44c39-47-4-88-46-58z" fill="#{p["accent"]}" stroke="#{s["ink"]}" stroke-width="7"/>
    </svg>'''


def art_leftBankCafe(t):
    """左岸咖啡馆：条纹雨棚 + 咖啡杯（爱心拉花）+ 牛角包 + 蓝窗。"""
    p = palette(t, "light")
    s = t["sticker"]
    stripes = "".join(f'<rect x="{i*78}" y="0" width="78" height="95" fill="{"#FFF9E7" if i % 2 == 0 else "#" + s["secondary"][0]}"/>'
                      for i in range(8))
    scallops = "".join(
        f'<path d="M{i*39} 95 q19.5 36 39 0 z" fill="{"#FFF9E7" if i % 2 == 0 else "#" + s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="4"/>'
        for i in range(16))
    return _sticker_canvas(s["sky"][0]) + f'''
      {stripes}
      <rect x="0" y="0" width="622" height="95" fill="none" stroke="#{s["ink"]}" stroke-width="0"/>
      {scallops}
      <line x1="0" y1="95" x2="622" y2="95" stroke="#{s["ink"]}" stroke-width="7"/>
      <g fill="none" stroke="#{p["accent"]}" stroke-width="13" stroke-linecap="round">
        <path d="M110 200q144-91 288 0"/><path d="M146 242q108-64 216 0"/>
      </g>
      <circle cx="498" cy="205" r="56" fill="#{s["tertiary"][0]}" stroke="#{s["ink"]}" stroke-width="7"/>
      <path d="M474 210h48m-24-24v48" stroke="#FFF9E7" stroke-width="8" stroke-linecap="round"/>
      <g transform="translate(0 30)">
        <path d="M84 346Q198 297 311 385Q424 297 538 346v167q-114-45-227 35-113-80-227-35z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="8" transform="translate(9 10)"/>
        <path d="M84 327Q198 278 311 366Q424 278 538 327v167q-114-45-227 35-113-80-227-35z" fill="#FFF9E7" stroke="#{s["ink"]}" stroke-width="9"/>
        <path d="M107 350q96-31 184 42v109q-88-49-184-25z" fill="#{p["surface2"]}"/>
        <path d="M331 392q88-73 184-42v126q-96-24-184 25z" fill="#{s["sky"][0]}"/>
        <path d="M311 366v182" stroke="#{s["ink"]}" stroke-width="6"/>
        <path d="M368 438h112v52c0 46-112 46-112 0z" fill="#FFF0C9" stroke="#{s["ink"]}" stroke-width="7"/>
        <path d="M480 452h22c54 0 49 48 0 48h-22" fill="none" stroke="#{s["ink"]}" stroke-width="9"/>
        <path d="M404 470c-17-13-29 9-11 22l18 13 12-16c14-18-1-33-19-19z" fill="#{s["secondary"][0]}"/>
        <path d="M112 500c-12-66 66-102 111-60 33-44 100-3 75 49-19 39-57 71-96 65-47-6-79-19-90-54z" fill="#E8A74B" stroke="#{s["ink"]}" stroke-width="8"/>
        <path d="m148 455 40 79m-2-96 41 93m-5-72 30 53" fill="none" stroke="#C87942" stroke-width="7"/>
      </g>
    </svg>'''


def art_seineNight(t):
    """塞纳星夜：金月 + 粉云 + 星 + 河波 + 音符，午夜蓝底。"""
    p = palette(t, "dark")
    s = t["sticker"]
    stars = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#{p["accent"]}"/>'
                    for x, y, r in [(75, 88, 5), (164, 58, 4), (495, 76, 5), (558, 211, 4), (101, 282, 4)])
    sparkles = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#{s["tertiary"][0]}"/>'
                       for x, y, r in [(230, 104, 4), (524, 333, 5), (65, 390, 4)])
    return _sticker_canvas(s["sky"][0]) + f'''
      {stars}{sparkles}
      <path d="M441 58c-85 15-108 124-38 174 39 28 84 24 111 10-32 56-103 71-150 27-83-70-53-196 38-225 15-5 29-2 39 14z" fill="#{p["accent"]}" stroke="#{s["ink"]}" stroke-width="6"/>
      <path d="M71 180c23-38 70-20 66 14 28-19 63 4 48 36H64c-17-24-4-45 7-50z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="5"/>
      <path d="m210 107 9 20 21 8-21 9-9 21-8-21-21-9 21-8z" fill="#{p["accent"]}"/>
      <path d="M126 285q137-90 274 0m-239 38q102-63 204 0" fill="none" stroke="#{s["secondary"][0]}" stroke-width="13" stroke-linecap="round"/>
      <g transform="translate(0 -6)">
        <path d="M84 362Q198 313 311 401Q424 313 538 362v151q-114-45-227 35-113-80-227-35z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="8" transform="translate(9 10)"/>
        <path d="M84 343Q198 294 311 382Q424 294 538 343v151q-114-45-227 35-113-80-227-35z" fill="#{p["ink"]}" stroke="#{s["ink"]}" stroke-width="9"/>
        <path d="M107 366q96-31 184 42v93q-88-49-184-25z" fill="#{p["ink"]}"/>
        <path d="M331 408q88-73 184-42v110q-96-24-184 25z" fill="#{p["surface2"]}"/>
        <path d="M311 382v166" stroke="#{s["ink"]}" stroke-width="6"/>
      </g>
      <path d="M30 535q38-27 76 0t76 0 76 0 76 0 76 0 76 0 76 0 76 0M20 577q38-27 76 0t76 0 76 0 76 0 76 0 76 0 76 0 76 0" fill="none" stroke="#{s["tertiary"][0]}" stroke-width="10" stroke-linecap="round"/>
      <path d="M492 190v72l-30-8c-27 0-26 29 0 29 18 0 30-11 30-28v-42l38 10v47l-26-7c-24 0-23 26 0 26 16 0 26-9 26-25v-86z" fill="#{s["tertiary"][0]}" stroke="#{s["ink"]}" stroke-width="4"/>
    </svg>'''


def art_provenceHoliday(t):
    """普罗旺斯假日：暖阳 + 丘陵 + 薰衣草花束 + 小花，天蓝明信片底。"""
    p = palette(t, "light")
    s = t["sticker"]
    sunrays = "".join(
        f'<path d="M478 {121 + 92 * __import__("math").sin(__import__("math").radians(a)):.0f} '
        f'L478 {121 + 118 * __import__("math").sin(__import__("math").radians(a)):.0f} '
        f'" stroke="none"/>' for a in [])  # placeholder replaced below
    import math
    rays = ""
    for a in range(0, 360, 30):
        x1 = 478 + 84 * math.cos(math.radians(a)); y1 = 121 + 84 * math.sin(math.radians(a))
        x2 = 478 + 110 * math.cos(math.radians(a)); y2 = 121 + 110 * math.sin(math.radians(a))
        rays += f'<line x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}"/>'
    lav = ""
    for bx, by in [(452, 380), (416, 470), (516, 486)]:
        lav += f'<path d="M{bx} {by + 190} V{by}" stroke="#{s["ink"]}" stroke-width="7" stroke-linecap="round" fill="none"/>'
        for k in range(6):
            yy = by - k * 26
            lav += (f'<ellipse cx="{bx - 13}" cy="{yy}" rx="11" ry="15" fill="#{p["accent"]}" stroke="#{s["ink"]}" stroke-width="4" transform="rotate(-24 {bx - 13} {yy})"/>'
                    f'<ellipse cx="{bx + 13}" cy="{yy}" rx="11" ry="15" fill="#{p["accent"]}" stroke="#{s["ink"]}" stroke-width="4" transform="rotate(24 {bx + 13} {yy})"/>')
    return _sticker_canvas(s["sky"][0]) + f'''
      <circle cx="478" cy="121" r="66" fill="#{s["tertiary"][0]}" stroke="#{s["ink"]}" stroke-width="6"/>
      <g stroke="#{s["ink"]}" stroke-width="5" stroke-linecap="round">{rays}</g>
      <path d="M0 411q140-169 276-65 157-176 346-13v289H0z" fill="#79AD72" stroke="#{s["ink"]}" stroke-width="6"/>
      <path d="M0 517q187-101 336-34 153-84 286-8v147H0z" fill="#E5A778"/>
      <path d="M135 167c-47-47-71 14-25 28-32 30 20 59 35 16 34 23 59-28 19-39 19-43-35-54-29-5z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="6"/>
      <path d="m139 175 8 64" stroke="#{s["ink"]}" stroke-width="5"/>
      <g transform="translate(0 -14)">
        <path d="M84 337Q198 288 311 376Q424 288 538 337v155q-114-45-227 35-113-80-227-35z" fill="#{s["secondary"][0]}" stroke="#{s["ink"]}" stroke-width="8" transform="translate(9 10)"/>
        <path d="M84 318Q198 269 311 357Q424 269 538 318v155q-114-45-227 35-113-80-227-35z" fill="#FFF9E9" stroke="#{s["ink"]}" stroke-width="9"/>
        <path d="M107 341q96-31 184 42v97q-88-49-184-25z" fill="#{p["surfaceSunken"]}"/>
        <path d="M331 383q88-73 184-42v114q-96-24-184 25z" fill="#{p["surface2"]}"/>
        <path d="M311 357v170" stroke="#{s["ink"]}" stroke-width="6"/>
      </g>
      {lav}
      <path d="m186 115 10 22 23 9-23 9-10 23-9-23-23-9 23-9z" fill="#{s["tertiary"][0]}" stroke="#{s["ink"]}" stroke-width="4"/>
    </svg>'''


def _manga(p, inner, size=240):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">'
            f'<rect width="{size}" height="{size}" fill="#{p["bg"]}"/>{inner}</svg>')


def _halftone(c, x0, y0, cols, rows, gap=18, r=3.4):
    return "".join(f'<circle cx="{x0 + i * gap}" cy="{y0 + j * gap}" r="{r}" fill="#{c}"/>'
                   for j in range(rows) for i in range(cols))


def art_mangaShonen(t):
    """朱砂爆裂星形 + ドンッ！ + 速度线 + 网点。"""
    p = palette(t, "light")
    import math
    pts = []
    for i in range(24):
        a = math.radians(i * 15)
        r = 96 if i % 2 == 0 else 58
        pts.append(f"{120 + r * math.cos(a):.0f},{120 + r * math.sin(a):.0f}")
    burst = " ".join(pts)
    speed = "".join(f'<line x1="240" y1="{10 + i * 22}" x2="{132 + i * 12}" y2="{52 + i * 16}"/>'
                    for i in range(4))
    return _manga(p, f'''
      <g stroke="#{p["accent"]}" stroke-width="5" stroke-linecap="round" opacity="0.9">{speed}</g>
      <g fill="#{p["accent"]}" opacity="0.9">{_halftone(p["accent"], 20, 168, 4, 3)}</g>
      <polygon points="{burst}" fill="#{p["accent"]}" stroke="#{p["ink"]}" stroke-width="6" stroke-linejoin="round"/>
      <text x="120" y="136" text-anchor="middle" font-family="sans-serif" font-size="34" font-weight="900" fill="#{p["onAccent"]}">ドンッ!</text>
      <rect x="152" y="150" width="70" height="72" rx="4" fill="#{p["surface2"]}" stroke="#{p["ink"]}" stroke-width="6"/>
      <line x1="164" y1="170" x2="210" y2="170" stroke="#{p["ink"]}" stroke-width="5" stroke-linecap="round"/>
      <line x1="164" y1="188" x2="210" y2="188" stroke="#{p["ink"]}" stroke-width="5" stroke-linecap="round"/>
      <line x1="164" y1="206" x2="198" y2="206" stroke="#{p["ink"]}" stroke-width="5" stroke-linecap="round"/>''')


def art_mangaShojo(t):
    """爱心对话框 + キラッ☆ + 星光 + 粉点。"""
    p = palette(t, "light")
    spark = "".join(f'<path d="M{x} {y} l4 10 10 4 -10 4 -4 10 -4 -10 -10 -4 10 -4 z" fill="#{p["accent"]}"/>'
                    for x, y in [(36, 40), (206, 148), (58, 200)])
    heart = ('M120 184 C58 136 38 100 60 74 C78 54 106 60 120 84 '
             'C134 60 162 54 180 74 C202 100 182 136 120 184 Z')
    return _manga(p, f'''
      <g fill="#{p["accent"]}">{_halftone(p["accent"], 188, 24, 3, 3, 16, 3)}</g>
      <g fill="#{p["surface2"]}">{_halftone(p["surface2"], 26, 208, 3, 2, 16, 3.2)}</g>
      {spark}
      <path d="{heart}" fill="#FFFFFF" stroke="#{p["ink"]}" stroke-width="6" stroke-linejoin="round"/>
      <text x="120" y="112" text-anchor="middle" font-family="sans-serif" font-size="26" font-weight="900" fill="#{p["accent"]}">キラッ☆</text>
      <rect x="162" y="168" width="58" height="54" rx="18" fill="#{p["accentSoft"]}" stroke="#{p["ink"]}" stroke-width="6"/>
      <path d="M180 192 l3 8 8 3 -8 3 -3 8 -3 -8 -8 -3 8 -3 z" fill="#{p["accent"]}"/>''')


def art_mangaNoir(t):
    """锯齿黄框对话框（三点省略）+ 放大镜 + 速度线，墨夜底。"""
    p = palette(t, "dark")
    # 锯齿对话框：矩形 + 左下尾巴，边缘用折线做锯齿感
    import math
    top = [(30 + i * 16, 58 + (7 if i % 2 else 0)) for i in range(11)]
    pts = top + [(206, 118)] + [(190 - i * 16, 118 - (7 if i % 2 else 0)) for i in range(1, 11)] + [(30, 118), (30, 58)]
    zig = "M" + " L".join(f"{x:.0f} {y:.0f}" for x, y in pts) + " Z"
    zig = "M30 58 L206 58 L206 118 L112 118 L88 146 L96 118 L30 118 Z"
    speed = "".join(f'<line x1="10" y1="{230 - i * 26}" x2="{96 + i * 12}" y2="{168 - i * 16}"/>' for i in range(4))
    dots = "".join(f'<circle cx="{x}" cy="92" r="7" fill="#{p["accent"]}"/>' for x in (76, 106, 136))
    return _manga(p, f'''
      <g stroke="#{p["ink"]}" stroke-width="4" stroke-linecap="round" opacity="0.55">{speed}</g>
      <g fill="#{p["ink"]}" opacity="0.5">{_halftone(p["ink"], 186, 196, 3, 2, 16, 3)}</g>
      <path d="{zig}" fill="#{p["surface"]}" stroke="#{p["accent"]}" stroke-width="6" stroke-linejoin="round"/>
      {dots}
      <circle cx="182" cy="186" r="30" fill="none" stroke="#{p["ink"]}" stroke-width="6"/>
      <line x1="204" y1="208" x2="228" y2="232" stroke="#{p["ink"]}" stroke-width="8" stroke-linecap="round"/>
      <path d="M168 178 a18 18 0 0 1 14 -8" stroke="#{p["accent"]}" stroke-width="4" fill="none" stroke-linecap="round"/>''')


def art_mangaPop(t):
    """黄底蓝点 + 红蓝撞色块 + バンッ! 面板。"""
    p = palette(t, "light")
    return _manga(p, f'''
      <g fill="#{p["accent"]}" opacity="0.85">{_halftone(p["accent"], 22, 168, 4, 4, 20, 4)}</g>
      <rect x="158" y="18" width="64" height="64" fill="#FA5252" stroke="#{p["ink"]}" stroke-width="6"/>
      <rect x="18" y="158" width="60" height="60" fill="#{p["accent"]}" stroke="#{p["ink"]}" stroke-width="6"/>
      <g>
        <rect x="30" y="34" width="146" height="80" rx="6" fill="#{p["surface"]}" stroke="#{p["ink"]}" stroke-width="7"/>
        <path d="M64 112 L48 148 L98 114 Z" fill="#{p["surface"]}" stroke="#{p["ink"]}" stroke-width="7" stroke-linejoin="round"/>
        <rect x="30" y="34" width="146" height="80" rx="6" fill="none" stroke="#{p["ink"]}" stroke-width="7"/>
        <text x="103" y="88" text-anchor="middle" font-family="sans-serif" font-size="32" font-weight="900" fill="#{p["ink"]}">バンッ!</text>
      </g>
      <circle cx="196" cy="196" r="22" fill="#{p["surface2"]}" stroke="#{p["ink"]}" stroke-width="6"/>
      <path d="M188 196 l6 6 12 -14" stroke="#{p["accent"]}" stroke-width="5" fill="none" stroke-linecap="round" stroke-linejoin="round"/>''')


ART_FUNCS = {t["raw"]: globals()[f"art_{t['art']}"] for t in THEMES}


def render(raw):
    return ART_FUNCS[raw](BY_RAW[raw])


if __name__ == "__main__":
    out = Path(__file__).parent / "art"
    out.mkdir(exist_ok=True)
    for t in THEMES:
        svg = render(t["raw"])
        (out / f"Edition-{t['raw']}.svg").write_text(svg, encoding="utf-8")
        print(f"art/Edition-{t['raw']}.svg  {len(svg)} bytes")
