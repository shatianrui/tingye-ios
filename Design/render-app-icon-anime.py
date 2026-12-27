#!/usr/bin/env python3
"""生成「听页」动漫元素风格 App 图标（1024x1024，RGB 无 alpha）。

- 默认图标（AppIcon）：浅桃/深夜两套 + tinted 单色版，红重新设计为动漫风格
  （粗墨线分格 + 网点 + 速度线 + 星光 + 一道音波）。
- 精品主题与漫画主题各一套对应的 alternate icon，随主题自动切换。

用法: python3 Design/render-app-icon-anime.py
"""
import math
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..", "Tingye", "Resources")
ASSETS = os.path.join(ROOT, "Assets.xcassets")
FONT = os.path.join(ROOT, "NotoSerifCJKsc-Regular.otf")
S = 2  # 超采样倍数
SIZE = 1024 * S


def hx(v):
    return ((v >> 16) & 255, (v >> 8) & 255, v & 255)


def star(draw, cx, cy, r, fill, inner=0.28):
    pts = []
    for i in range(8):
        ang = -math.pi / 2 + i * math.pi / 4
        rad = r if i % 2 == 0 else r * inner
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    draw.polygon(pts, fill=fill)


def halftone(draw, box, spacing, color, max_r, corner="tr"):
    """角落网点（漫画 screentone）。"""
    x0, y0, x1, y1 = box
    cx = x1 if corner in ("tr", "br") else x0
    cy = y0 if corner in ("tr", "tl") else y1
    y = y0 + spacing // 2
    while y < y1:
        x = x0 + spacing // 2
        while x < x1:
            d = math.hypot(x - cx, y - cy)
            r = max_r * max(0.0, 1.0 - d / max(x1 - x0, y1 - y0))
            if r > 0.6:
                draw.ellipse([x - r, y - r, x + r, y + r], fill=color)
            x += spacing
        y += spacing


def speed_lines(draw, cx, cy, r0, r1, a0, a1, count, color, width):
    for i in range(count):
        t = i / max(1, count - 1)
        ang = a0 + (a1 - a0) * t
        x0 = cx + r0 * math.cos(ang)
        y0 = cy + r0 * math.sin(ang)
        ln = r1 * (0.55 + 0.45 * (0.5 + 0.5 * math.sin(t * math.pi * 3)))
        x1 = cx + ln * math.cos(ang)
        y1 = cy + ln * math.sin(ang)
        draw.line([x0, y0, x1, y1], fill=color, width=width)


def sound_arcs(draw, cx, cy, r, color, width, a0=-55, a1=55, count=3):
    for i in range(count):
        rr = r + i * r * 0.55
        draw.arc([cx - rr, cy - rr, cx + rr, cy + rr], a0, a1, fill=color, width=width)


def heart(draw, cx, cy, s, fill):
    draw.ellipse([cx - s, cy - s * 0.6, cx - s * 0.05, cy + s * 0.25], fill=fill)
    draw.ellipse([cx + s * 0.05, cy - s * 0.6, cx + s, cy + s * 0.25], fill=fill)
    draw.polygon([(cx - s * 0.97, cy + s * 0.1), (cx + s * 0.97, cy + s * 0.1), (cx, cy + s)], fill=fill)


def crown(draw, cx, cy, s, fill):
    draw.polygon([(cx - s, cy + s * 0.55), (cx - s, cy - s * 0.35), (cx - s * 0.5, cy + s * 0.05),
                  (cx, cy - s), (cx + s * 0.5, cy + s * 0.05), (cx + s, cy - s * 0.35),
                  (cx + s, cy + s * 0.55)], fill=fill)
    draw.rectangle([cx - s, cy + s * 0.55, cx + s, cy + s * 0.8], fill=fill)


def magnifier(draw, cx, cy, r, color, width):
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], outline=color, width=width)
    a = math.pi / 4
    draw.line([cx + r * 0.72, cy + r * 0.72, cx + r * 1.45, cy + r * 1.45], fill=color, width=width)


def moon(draw, cx, cy, r, fill):
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)
    draw.ellipse([cx - r * 0.35, cy - r * 0.9, cx + r * 1.3, cy + r * 0.9], fill=None)


def waves(draw, x0, y, x1, color, width, amp=14 * S, seg=28):
    pts = []
    for i in range(seg + 1):
        x = x0 + (x1 - x0) * i / seg
        pts.append((x, y + amp * math.sin(i / seg * math.pi * 2)))
    draw.line(pts, fill=color, width=width, joint="curve")


def flower(draw, cx, cy, r, petal, center):
    for i in range(5):
        ang = -math.pi / 2 + i * 2 * math.pi / 5
        px, py = cx + r * 0.62 * math.cos(ang), cy + r * 0.62 * math.sin(ang)
        draw.ellipse([px - r * 0.5, py - r * 0.5, px + r * 0.5, py + r * 0.5], fill=petal)
    draw.ellipse([cx - r * 0.4, cy - r * 0.4, cx + r * 0.4, cy + r * 0.4], fill=center)


def bolt(draw, cx, cy, s, fill):
    draw.polygon([(cx + s * 0.25, cy - s), (cx - s * 0.45, cy + s * 0.15), (cx - s * 0.05, cy + s * 0.15),
                  (cx - s * 0.25, cy + s), (cx + s * 0.45, cy - s * 0.15), (cx + s * 0.05, cy - s * 0.15)], fill=fill)


def base(theme):
    """通用漫画分格底座：网点 + 粗墨线面板 + 「听」+ 音波 + 速度线 + 星光。返回 (img, panel_box)。"""
    bg, panel, ink, accent, deco = theme["bg"], theme["panel"], theme["ink"], theme["accent"], theme["deco"]
    img = Image.new("RGB", (SIZE, SIZE), hx(bg))
    d = ImageDraw.Draw(img)
    halftone(d, (int(SIZE * 0.66), 0, SIZE, int(SIZE * 0.34)), 26 * S, hx(accent), 7 * S, corner="tr")
    halftone(d, (0, int(SIZE * 0.78), int(SIZE * 0.3), SIZE), 26 * S, hx(accent), 6 * S, corner="bl")
    px0, py0, px1, py1 = int(SIZE * 0.17), int(SIZE * 0.2), int(SIZE * 0.83), int(SIZE * 0.86)
    d.rounded_rectangle([px0, py0, px1, py1], radius=64 * S, fill=hx(panel), outline=hx(ink), width=16 * S)
    font = ImageFont.truetype(FONT, int(300 * S))
    glyph = "听"
    bb = d.textbbox((0, 0), glyph, font=font)
    gw, gh = bb[2] - bb[0], bb[3] - bb[1]
    gx, gy = (px0 + px1) / 2 - gw / 2 - 40 * S, (py0 + py1) / 2 - gh / 2 - bb[1]
    d.text((gx, gy), glyph, font=font, fill=hx(theme["glyph"]))
    sound_arcs(d, (px0 + px1) / 2 + 150 * S, (py0 + py1) / 2, 46 * S, hx(accent), 14 * S)
    speed_lines(d, px0 + 40 * S, py1 - 30 * S, 30 * S, 150 * S, math.pi * 0.9, math.pi * 1.45, 5, hx(ink), 8 * S)
    star(d, px1 - 90 * S, py0 + 80 * S, 42 * S, hx(deco))
    star(d, px0 + 110 * S, py0 + 70 * S, 24 * S, hx(deco), inner=0.35)
    if theme.get("motif"):
        theme["motif"](d, (px0 + px1) / 2, py1 - 110 * S)
    return img


def save(img, rel):
    out = os.path.join(ASSETS, rel)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.resize((1024, 1024), Image.LANCZOS).convert("RGB").save(out)
    print("wrote", out)


THEMES = {
    "AppIcon": dict(bg=0xF8CBA6, panel=0x1F2A44, ink=0x14101B, accent=0xF8CBA6, glyph=0xF8CBA6, deco=0xC8552E),
    "AppIcon-dark": dict(bg=0x0D1020, panel=0x1B2440, ink=0xF8CBA6, accent=0xF8CBA6, glyph=0xF8CBA6, deco=0xE8935C),
    "AppIcon-tinted": dict(bg=0x111111, panel=0x2A2A2A, ink=0xEAEAEA, accent=0xEAEAEA, glyph=0xEAEAEA, deco=0xBDBDBD),
    "AppIcon-PaperEdit": dict(bg=0xF6EFE3, panel=0x7A2E3C, ink=0x2B2126, accent=0xE3B7A0, glyph=0xFBF3EA, deco=0xD9A441,
                              motif=lambda d, cx, cy: flower(d, cx, cy, 46 * S, hx(0xE493A3), hx(0xD9A441))),
    "AppIcon-DistantPeaks": dict(bg=0xFAF5E9, panel=0x7A5A16, ink=0x26221A, accent=0xF0E6C4, glyph=0xFFFDF4, deco=0xFFFDF4,
                                 motif=lambda d, cx, cy: crown(d, cx, cy, 60 * S, hx(0xFFFDF4))),
    "AppIcon-SwissGrid": dict(bg=0xF7F9FB, panel=0x2E4E8F, ink=0x1C2836, accent=0xE0E8F5, glyph=0xF7FAFF, deco=0x9DB9EC,
                              motif=lambda d, cx, cy: waves(d, cx - 130 * S, cy, cx + 130 * S, hx(0x9DB9EC), 12 * S)),
    "AppIcon-SoundField": dict(bg=0x14101B, panel=0x241C33, ink=0xE8C26A, accent=0xE8C26A, glyph=0xF4ECDF, deco=0xE8C26A,
                               motif=lambda d, cx, cy: moon(d, cx, cy, 52 * S, hx(0xE8C26A))),
    "AppIcon-MangaShonen": dict(bg=0xFFF9EC, panel=0xC81E1E, ink=0x191512, accent=0xFFD43B, glyph=0xFFFFFF, deco=0xFFD43B,
                                motif=lambda d, cx, cy: star(d, cx, cy, 60 * S, hx(0xFFD43B))),
    "AppIcon-MangaShojo": dict(bg=0xFFF5F8, panel=0xC2255C, ink=0x2B1622, accent=0xFFD4DF, glyph=0xFFFFFF, deco=0xFF8FBB,
                               motif=lambda d, cx, cy: heart(d, cx, cy, 52 * S, hx(0xFFD4DF))),
    "AppIcon-MangaNoir": dict(bg=0x0E0E14, panel=0x191922, ink=0xFFD43B, accent=0xFFD43B, glyph=0xF2F0E9, deco=0xFFD43B,
                             motif=lambda d, cx, cy: magnifier(d, cx, cy, 44 * S, hx(0xFFD43B), 12 * S)),
    "AppIcon-MangaPop": dict(bg=0xFFDE59, panel=0x0F5CB0, ink=0x141414, accent=0xFFFFFF, glyph=0xFFF6D6, deco=0xFF5C8A,
                             motif=lambda d, cx, cy: bolt(d, cx, cy, 70 * S, hx(0xFF5C8A))),
}

CONTENTS = """{
  "images": [
    {
      "filename": "%s.png",
      "idiom": "universal",
      "platform": "ios",
      "size": "1024x1024"
    }
  ],
  "info": { "author": "xcode", "version": 1 }
}
"""


def main():
    for name, theme in THEMES.items():
        img = base(theme)
        if name in ("AppIcon", "AppIcon-dark", "AppIcon-tinted"):
            # 主图标及其外观变体都放在 AppIcon.appiconset 内，不改动它的 Contents.json。
            save(img, f"AppIcon.appiconset/{'AppIcon' if name == 'AppIcon' else name}.png")
            continue
        save(img, f"{name}.appiconset/{name}.png")
        with open(os.path.join(ASSETS, f"{name}.appiconset", "Contents.json"), "w") as f:
            f.write(CONTENTS % name)


if __name__ == "__main__":
    main()
