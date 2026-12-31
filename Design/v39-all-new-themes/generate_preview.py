#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""由 spec.py + art.py 生成自包含的 preview.html（浏览器直接打开即可预览 16 款全新主题）。"""
import sys
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE))
from spec import THEMES, palette, PALETTE_KEYS
import art as artmod

SWATCH_LABELS = {
    "bg": "纸底", "surface": "卡片", "surface2": "次卡片", "surfaceSunken": "凹陷",
    "ink": "主文字", "ink2": "次文字", "ink3": "弱文字", "line": "装饰线",
    "accent": "主色", "accentSoft": "主色底", "onAccent": "主色上文字",
}


_N = [0]


def svg_inline(raw, cls=""):
    svg = artmod.render(raw)
    _N[0] += 1
    svg = svg.replace('id="c"', f'id="c{_N[0]}"').replace("url(#c)", f"url(#c{_N[0]})")
    # 去掉外层 svg 的 width/height，交给 CSS 控制
    svg = svg.replace('width="622" height="622"', 'width="100%" height="100%"', 1)
    svg = svg.replace('width="240" height="240"', 'width="100%" height="100%"', 1)
    if cls:
        svg = svg.replace("<svg ", f'<svg class="{cls}" ', 1)
    return svg


def swatches(t):
    def row(mode, title):
        p = palette(t, mode)
        cells = "".join(
            f'<div class="sw" title="{k} #{p[k]}"><i style="background:#{p[k]}"></i>'
            f'<b>{SWATCH_LABELS[k]}</b><span>#{p[k]}</span></div>'
            for k in PALETTE_KEYS)
        return f'<div class="swrow"><h4>{title}</h4><div class="swgrid">{cells}</div></div>'
    first = row("light", "固定深色 Dark" if t["fixed"] else "日间 Light")
    return first + ("" if t["fixed"] else row("dark", "夜间 Dark"))


def picker_card(t):
    p = palette(t, "light")
    badge = ('<span class="motto">' + (t.get("motto") or t.get("sfx")) + "</span>") if (t.get("motto") or t.get("sfx")) else ""
    css = ";".join([f"--c-surface:#{p['surface']}", f"--c-ink:#{p['ink']}", f"--c-ink3:#{p['ink3']}",
                    f"--c-accent:#{p['accent']}", f"--c-line:#{p['line']}", f"--c-rad:{min(20, t['radius'])}px"])
    return f'''
    <div class="pickercard" style="{css}">
      <div class="pc-banner">{svg_inline(t['raw'])}</div>
      <div class="pc-body">
        <div class="pc-tag">{t['numeral']} · {t['tag'].upper()}</div>
        <div class="pc-title">{t['title']}{badge}</div>
        <div class="pc-desc">{t['desc']}</div>
      </div>
    </div>'''


def _ratio(a, b):
    from check import ratio
    return ratio(a, b)


def phone(t, mode):
    p = palette(t, mode)
    g = t["group"]
    bg, surface, surface2 = p["bg"], p["surface"], p["surface2"]
    ink, ink2, ink3, line = p["ink"], p["ink2"], p["ink3"], p["line"]
    accent, accentSoft, onAccent = p["accent"], p["accentSoft"], p["onAccent"]
    covers = ""
    for c, label, fg in [("#" + accent, "岛屿物语", onAccent), ("#" + surface2, "夜航诗集", ink),
                         ("#" + accentSoft, "左岸随笔", ink), ("#" + line, "苔痕集", max((ink, bg), key=lambda c: _ratio(c, line)))]:
        covers += ('<div class="book"><div class="cover" style="background:' + c + '"><span style="color:#' + fg + ';text-shadow:none">' + label + '</span></div>'
                   '<div class="bt" style="background:#' + ink + '"></div>'
                   '<div class="bt s" style="background:#' + ink3 + '"></div></div>')
    sfx = ('<div class="sfx" style="border-color:#' + ink + ';color:#' + accent + ';background:#' + surface + '">'
           + t.get("sfx") + "</div>") if g == "manga" else ""
    motto = ('<div class="motto2" style="color:#' + accent + '">' + t.get("motto") + "</div>") if t.get("motto") else ""
    vars_css = ";".join([f"--bg:#{bg}", f"--surface:#{surface}", f"--surface2:#{surface2}", f"--ink:#{ink}",
                         f"--ink2:#{ink2}", f"--ink3:#{ink3}", f"--line:#{line}", f"--accent:#{accent}",
                         f"--accentSoft:#{accentSoft}", f"--onAccent:#{onAccent}", f"--rad:{t['radius']}px"])
    return f'''
    <div class="phone g-{g} m-{mode}" style="{vars_css}">
      <div class="screen">
        <div class="deco"></div>
        <div class="pbar"><b>听页</b><span class="gear">⚙</span></div>
        <div class="psearch" style="background:#{surface2}"></div>
        <div class="phead"><b style="color:#{ink}">书库</b>{sfx}{motto}</div>
        <div class="pgrid">{covers}</div>
        <div class="prow" style="background:#{surface};border-color:#{line}">
          <i style="background:#{accent}"></i>
          <div><div class="bt" style="background:#{ink}"></div><div class="bt s" style="background:#{ink3}"></div></div>
          <em style="color:#{accent}">▶</em>
        </div>
        <div class="ptab" style="background:#{surface};border-color:#{line};color:#{ink3}">
          <span class="on" style="color:#{accent}"><i></i>书库</span><span><i></i>阅读</span><span><i></i>统计</span><span><i></i>设置</span>
        </div>
      </div>
    </div>'''


def theme_section(t):
    phones = phone(t, "light") + ("" if t["fixed"] else phone(t, "dark"))
    group_name = {"essential": "基础 · 日常", "premium": "精品 · 法式浪漫", "sticker": "精品 · 法式贴纸", "manga": "漫画 · 连环画"}[t["group"]]
    return f'''
  <section class="theme" id="{t['raw']}">
    <div class="theme-head">
      <span class="no">{'NO.' if t['group'] != 'essential' else '基础 '}{t['numeral'].lstrip('·')}</span>
      <h2>{t['title']}</h2>
      <span class="en">{t['tag']}</span>
      <span class="grp">{group_name}</span>
      <span class="desc">{t['desc']}</span>
      <span class="old">原「{t['old']}」→ 新「{t['title']}」 · <code>{t['raw']}</code></span>
      {f'<span class="chip">{t.get("motto") or t.get("sfx")}</span>' if t.get('motto') or t.get('sfx') else ''}
    </div>
    <div class="cols">
      <div class="artbig">{svg_inline(t['raw'])}</div>
      <div class="mid">
        <h3>外观选择器卡片</h3>
        {picker_card(t)}
        <h3>配色（点击色块复制）</h3>
        {swatches(t)}
      </div>
      <div class="phones">
        <h3>书库界面模拟</h3>
        <div class="phonewrap">{phones}</div>
      </div>
    </div>
  </section>'''


CSS = """
:root{--paper:#f4f1ea;--ink:#1c1a17;--mut:#6e675c;--card:#fff;--line:#ddd6c8}
body.dark{--paper:#17150f;--ink:#f0ece2;--mut:#a49c8c;--card:#221f18;--line:#3a352a}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font-family:-apple-system,"PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;transition:background .2s}
header{padding:40px 28px 10px;max-width:1440px;margin:0 auto}
header h1{margin:0;font-size:30px}
header p{margin:10px 0 0;color:var(--mut);font-size:14px;line-height:1.8;max-width:980px}
header .bar{margin-top:14px;display:flex;gap:10px;align-items:center;flex-wrap:wrap}
header .bar a{font-size:13px;color:var(--ink);text-decoration:none;border:1px solid var(--line);border-radius:999px;padding:5px 12px;background:var(--card)}
header .bar a:hover{border-color:var(--ink)}
#modeBtn{cursor:pointer;font:inherit}
nav.toc{max-width:1440px;margin:16px auto 0;padding:0 28px;display:flex;gap:8px;flex-wrap:wrap}
nav.toc a{font-size:12.5px;text-decoration:none;color:var(--ink);background:var(--card);border:1px solid var(--line);padding:6px 11px;border-radius:10px}
nav.toc a i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-right:6px;vertical-align:-1px}
section.theme{max-width:1440px;margin:38px auto 0;padding:0 28px}
.theme-head{display:flex;align-items:baseline;gap:12px;flex-wrap:wrap;margin-bottom:16px;border-bottom:1px solid var(--line);padding-bottom:12px}
.no{font-family:ui-monospace,Menlo,monospace;font-weight:700;font-size:13px;border:1.5px solid var(--ink);padding:3px 9px;border-radius:8px;background:var(--card)}
.theme-head h2{margin:0;font-size:24px}
.theme-head .en{font-size:11.5px;color:var(--mut);letter-spacing:.14em;text-transform:uppercase}
.theme-head .grp{font-size:11px;color:var(--mut);border:1px dashed var(--line);padding:3px 8px;border-radius:999px}
.theme-head .old{font-size:11.5px;color:var(--mut);margin-left:auto}
.theme-head .desc{font-size:13px;color:var(--mut)}
.chip{font-size:12px;font-weight:600;background:var(--card);border:1px solid var(--line);border-radius:999px;padding:4px 10px}
.cols{display:grid;grid-template-columns:340px minmax(380px,1fr) 560px;gap:26px;align-items:start}
@media(max-width:1250px){.cols{grid-template-columns:1fr 1fr}.phones{grid-column:1/-1}}
@media(max-width:820px){.cols{grid-template-columns:1fr}}
.artbig{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:14px}
.artbig svg{width:100%;height:auto;border-radius:10px;display:block}
.mid h3,.phones h3{font-size:12px;color:var(--mut);text-transform:uppercase;letter-spacing:.1em;margin:18px 0 8px}
.mid h3:first-child,.phones h3:first-child{margin-top:0}
/* —— 选择器卡片 —— */
.pickercard{background:var(--c-surface);border:1px solid var(--c-line);border-radius:var(--c-rad);overflow:hidden;max-width:340px;color:var(--c-ink);box-shadow:0 3px 0 rgba(0,0,0,.05)}
.pc-banner{height:96px;background:var(--c-surface)}
.pc-banner svg{width:100%;height:100%;object-fit:cover;display:block}
.pc-body{padding:10px 12px 12px}
.pc-tag{font-family:ui-monospace,Menlo,monospace;font-size:9.5px;font-weight:600;letter-spacing:.08em;color:var(--c-accent)}
.pc-title{font-size:15px;font-weight:600;display:flex;align-items:center;gap:8px}
.pc-title .motto{font-size:9px;font-weight:600;background:var(--c-accent);color:var(--c-surface);padding:2px 7px;border-radius:5px;transform:rotate(-3deg)}
.pc-desc{font-size:11.5px;color:var(--c-ink3);margin-top:2px}
/* —— 色板 —— */
.swrow h4{margin:0 0 6px;font-size:11px;color:var(--mut)}
.swgrid{display:grid;grid-template-columns:repeat(auto-fill,minmax(86px,1fr));gap:6px;margin-bottom:14px}
.sw{background:var(--card);border:1px solid var(--line);border-radius:9px;overflow:hidden;cursor:pointer}
.sw i{display:block;height:34px}
.sw b{display:block;font-size:10px;padding:4px 6px 0}
.sw span{display:block;font-size:9px;color:var(--mut);padding:0 6px 5px;font-family:ui-monospace,Menlo,monospace}
/* —— 手机 —— */
.phonewrap{display:flex;gap:18px;flex-wrap:wrap}
.phone{width:248px;border:3px solid #141210;border-radius:36px;background:#000;padding:7px;flex:0 0 auto;box-shadow:7px 7px 0 rgba(0,0,0,.18)}
body.dark .phone{border-color:#000}
.screen{position:relative;height:470px;border-radius:28px;overflow:hidden;background:var(--bg);color:var(--ink);display:flex;flex-direction:column;font-size:11px}
.screen .deco{position:absolute;inset:0;pointer-events:none}
.g-manga .screen .deco{background-image:radial-gradient(circle,var(--ink) 1px,transparent 1.3px);background-size:11px 11px;opacity:.10}
.g-sticker .screen .deco{background-image:radial-gradient(circle,var(--accent) 1.2px,transparent 1.5px);background-size:19px 19px;opacity:.10}
.pbar{display:flex;justify-content:space-between;align-items:center;padding:12px 14px 4px;position:relative}
.pbar b{font-size:17px}
.gear{color:var(--ink3)}
.psearch{margin:6px 14px 0;height:24px;border-radius:999px;position:relative}
.phead{display:flex;align-items:center;gap:8px;padding:12px 14px 6px;position:relative}
.phead b{font-size:14px}
.sfx{font-weight:900;font-size:11px;border:2.5px solid;border-radius:8px;padding:2px 7px;transform:rotate(-4deg);background:#fff}
.motto2{font-size:10px;font-style:italic;opacity:.85}
.pgrid{display:grid;grid-template-columns:1fr 1fr;gap:10px;padding:6px 14px;position:relative}
.book .cover{height:86px;border-radius:calc(var(--rad)*.5);display:flex;align-items:flex-end;padding:6px;overflow:hidden}
.g-manga .book .cover{border:3px solid var(--ink);border-radius:4px;box-shadow:4px 4px 0 var(--ink)}
.book .cover span{font-size:9px;font-weight:700;color:#fff;text-shadow:0 1px 2px rgba(0,0,0,.4)}
.bt{height:6px;border-radius:3px;margin-top:6px;width:80%;opacity:.9}
.bt.s{width:55%;opacity:.5}
.prow{margin:10px 14px 0;border:1px solid;border-radius:calc(var(--rad)*.6);padding:8px 10px;display:flex;align-items:center;gap:9px;position:relative}
.g-manga .prow{border:3px solid var(--ink);box-shadow:4px 4px 0 var(--ink)}
.prow i{width:26px;height:26px;border-radius:6px;flex:0 0 auto}
.prow>div{flex:1}
.prow em{font-style:normal;font-size:12px}
.ptab{margin-top:auto;display:flex;justify-content:space-around;padding:8px 6px 12px;border-top:1px solid;font-size:9px;font-weight:600;position:relative}
.ptab span{display:flex;flex-direction:column;align-items:center;gap:3px}
.ptab i{width:15px;height:15px;border:2px solid currentColor;border-radius:4px}
footer{max-width:1440px;margin:50px auto 30px;padding:0 28px;color:var(--mut);font-size:12.5px;line-height:1.8}
"""

JS = """
const btn=document.getElementById('modeBtn');
btn.onclick=()=>{document.body.classList.toggle('dark');btn.textContent=document.body.classList.contains('dark')?'切换到日间预览':'切换到夜间预览';};
document.querySelectorAll('.sw').forEach(el=>el.onclick=()=>{
  const t=el.querySelector('span').textContent;navigator.clipboard&&navigator.clipboard.writeText(t);
  el.style.outline='2px solid currentColor';setTimeout(()=>el.style.outline='',500);});
"""


def main():
    parts = []
    for t in THEMES:
        parts.append(theme_section(t))
    toc = "".join(
        f'<a href="#{t["raw"]}"><i style="background:#{palette(t,"light")["accent"]}"></i>{t["numeral"].lstrip("·")} {t["title"]}</a>'
        for t in THEMES)
    html = f'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>听页 tingye-ios · v39 全新主题预览（16 款）</title>
<style>{CSS}</style>
</head>
<body>
<header>
  <h1>听页 · v39 全新主题预览</h1>
  <p>参照现有主题体系（4 基础 + 4 法式浪漫 + 4 法式贴纸 + 4 漫画）把 <b>全部 16 款主题换成全新概念</b>：新名称、新配色（明暗均通过 WCAG 4.5:1 正文对比度，见 <code>check.py</code>）、新插画、新文案 / 拟声词。存储 ID 与强制深色名单保持不变，落地无需迁移。本页为纯预览，未修改任何 App 代码。</p>
  <div class="bar">
    <button id="modeBtn">切换到夜间预览</button>
    <a href="#terracotta">从基础 1 开始</a>
  </div>
</header>
<nav class="toc">{toc}</nav>
{''.join(parts)}
<footer>
  <b>交付物</b>：<code>spec.py</code>（16 套主题的完整配色/文案规格）· <code>art/Edition-*.svg</code>（16 张新插画母版）· <code>previews/*.png</code>（截图）· <code>preview.html</code>（本页）。<br>
  <b>验证</b>：<code>python3 check.py</code> 输出 ALL PASS（正文 ≥4.5:1，控件轨道 ≥3:1）。<br>
  <b>下一步</b>（待你确认预览后）：把新配色写入 <code>Tingye/Theme.swift</code> 的 <code>ThemePalette</code>、替换 <code>Tingye/Resources/Assets.xcassets/Edition-*.imageset/art.svg</code>、更新 <code>directionTitle/collectionTag/Description/motto/sfxWord</code> 文案与本地化、同步 App 图标，再跑 <code>scripts/verify-collection-contrast.py</code> 复核。
</footer>
<script>{JS}</script>
</body>
</html>'''
    out = HERE / "preview.html"
    out.write_text("\n".join(line.rstrip() for line in html.splitlines()) + "\n", encoding="utf-8")
    print(f"wrote {out} ({len(html)} bytes)")


if __name__ == "__main__":
    main()
