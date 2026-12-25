# 听页 · v33「浪漫主义」Romantisme — 可视化预览

四套精品主题的法国浪漫主义重设计预览。存储 ID 不变（`paperEdit` / `distantPeaks` / `swissGrid` / `soundField`），旧偏好与已保存纸色平滑迁移。

> 完整设计令牌与落地范围见 [DESIGN.md](DESIGN.md)，可交互 HTML 稿见 [index.html](index.html)。

## 总览

![四套主题日夜总览](previews/overview.png)

## NO.01 波尔多 · Bordeaux — `paperEdit`

象牙纸 + 酒红。玫瑰徽章、胶囊按钮、宋体衬线标题。

![波尔多 日间](previews/paperEdit-light.png) ![波尔多 夜间](previews/paperEdit-dark.png)

## NO.02 凡尔赛 · Versailles — `distantPeaks`

奶油纸 + 古董金。鸢尾花徽章、描金发丝线。

![凡尔赛 日间](previews/distantPeaks-light.png) ![凡尔赛 夜间](previews/distantPeaks-dark.png)

## NO.03 塞纳河 · La Seine — `swissGrid`

冷纸白 + 河蓝。河波徽章、副刊版式。

![塞纳河 日间](previews/swissGrid-light.png) ![塞纳河 夜间](previews/swissGrid-dark.png)

## NO.04 午夜巴黎 · Minuit à Paris — `soundField`（始终深色）

深紫黑纸 + 烛金。星月徽章、跟读句烛金高亮。

![午夜巴黎](previews/soundField-dark.png)

## 配色令牌

| 主题 | 日间纸 / 主色 | 夜间纸 / 主色 |
| --- | --- | --- |
| 波尔多 | `#F6EFE3` / `#7A2E3C` | `#211A20` / `#E493A3` |
| 凡尔赛 | `#FAF5E9` / `#7A5A16` | `#1B1917` / `#E3C878` |
| 塞纳河 | `#F7F9FB` / `#2E4E8F` | `#121826` / `#9DB9EC` |
| 午夜巴黎 | 始终 `#14101B` / `#E8C26A` | 同左 |

对比度校验：文本 216/216 ≥ 4.5:1，功能边界 42/42 ≥ 3:1（`scripts/verify-collection-contrast.py`）。插画为轻量 SVG 矢量资源（四张共约 8 KB）。
