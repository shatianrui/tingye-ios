# 听页 · v38 主题重设计（8 精品 + 4 漫画，全部重做）

浏览器打开本目录的 `preview.html` 即可预览全部 12 款重设计主题：插画横幅、外观选择器卡片、明暗配色色板、书库界面手机模拟。页面可整体切换日间/夜间展示台。

**状态：已落地**（`apply.py` 已把 spec 写入 `Tingye/Theme.swift`、测试期望、`Localizable.xcstrings` 与 `Edition-*.imageset/art.svg`；占位封面与 `coverUIColor` 色调同步更新）。预览页保留作设计留档。

## 设计原则

- **存储 ID 全部保持不变**（`paperEdit` … `mangaPop`），升级无需迁移，旧偏好映射继续有效。
- 每套主题保留原有概念与 App 图标母题，只做「焕新」：全新明暗配色 + 全新插画 + 刷新文案。
- 全部配色通过 WCAG：正文 ≥ 4.5:1、功能控件轨道（ink3）≥ 3:1，`python3 check.py` 输出 `ALL PASS`（规则与 `scripts/verify-collection-contrast.py` 一致）。
- 浪漫主义四款插画延续 622×622 饰框传统；法式贴纸四款为 622×622 圆角全彩场景；漫画四款为 240×240 分镜面板。

## 12 款主题一览

| NO. | 名称 | rawValue | 新主色（日/夜） | 插画母题 | 一句话文案 |
| --- | --- | --- | --- | --- | --- |
| Ⅰ | 波尔多 | `paperEdit` | `#701F30` / `#EFA3B2` | 火漆玫瑰徽章 | 赤褐酒红 · 火漆玫瑰 · 象牙信笺 |
| Ⅱ | 凡尔赛 | `distantPeaks` | `#7A5510` / `#E8C96F` | 描金鸢尾钥匙 | 古董描金 · 鸢尾钥匙 · 奶油宫纸 |
| Ⅲ | 塞纳河 | `swissGrid` | `#1D4FA3` / `#A9C6F2` | 纸雕河桥 + 金色日轮 | 塞纳河蓝 · 纸雕河桥 · 网格副刊 |
| Ⅳ | 午夜巴黎 | `soundField` | `#EFC96E`（固定深色） | 弯月睡猫 + 星 | 靛黑午夜 · 弯月睡猫 · 烛金星子 |
| Ⅴ | 巴黎情书 | `parisLove` | `#A12C55` / `#FF9EB9` | 情书火漆 + 邮票 + 鸢尾 | 蜜桃粉 × 鸢尾紫 · 情书火漆贴纸 |
| Ⅵ | 左岸咖啡 | `leftBankCafe` | `#2F6B4A` / `#93D6AC` | 雨棚 + 咖啡 + 牛角包 | 开心果绿 × 焦糖橙 · 雨棚咖啡馆 |
| Ⅶ | 塞纳星夜 | `seineNight` | `#FFCB5C`（固定深色） | 金月粉云 + 河波音符 | 午夜蓝 × 月光金 · 星夜河波 |
| Ⅷ | 普罗旺斯假日 | `provenceHoliday` | `#7442A8` / `#C9A0F0` | 暖阳丘陵 + 薰衣草 | 薰衣草紫 × 向日葵黄 · 田园明信片 |
| Ⅸ | 热血少年 | `mangaShonen` | `#C42517` / `#FF6B52` | 朱砂爆裂星 + ドンッ! | 朱砂爆裂 · 放射速度线 |
| Ⅹ | 少女星光 | `mangaShojo` | `#C22556` / `#FF8FBB` | 爱心对话框 + キラッ☆ | 樱粉爱心 · 星光闪烁 |
| Ⅺ | 暗夜推理 | `mangaNoir` | `#FFC93C`（固定深色） | 黄框三点省略 + 放大镜 | 墨夜黄线 · 静默推理 |
| Ⅻ | 波普涂鸦 | `mangaPop` | `#0F53A8` / `#74C0FC` | 撞色块 + バンッ! 面板 | 撞色涂鸦 · Ben-Day 网点 |

完整 11 色明暗配色（bg/surface/surface2/surfaceSunken/ink/ink2/ink3/line/accent/accentSoft/onAccent）、贴纸主题的 secondary/tertiary/sky/ink、圆角等度量全部在 `spec.py`，`preview.html` 中的色板即来源于此。

## 文件

- `spec.py` — 12 套主题的机读规格（配色 + 文案 + 半径），落地时直接改写 `Tingye/Theme.swift`。
- `check.py` — 对 spec 跑 WCAG 对比度检查（与仓库脚本同规则）。
- `art.py` — 插画生成器，`python3 art.py` 重新生成 `art/Edition-*.svg`。
- `art/Edition-*.svg` — 12 张新插画母版（替换 `Tingye/Resources/Assets.xcassets/Edition-*.imageset/art.svg`）。
- `generate_preview.py` — 由 spec + art 生成 `preview.html`。
- `preview.html` — 自包含预览页（内联 SVG，无外链）。
- `previews/` — 插画渲染小样与整页截图（qlmanage 渲染）。

## 落地记录（已执行）

1. `Theme.swift` 的 `ThemePalette` 中 12 个 `private static let` 按 `spec.py` 换色；`stickerSecondary/stickerTertiary/stickerSky/stickerInk` 同步。
2. `collectionDescription` / `collectionTag` / `motto` / `sfxWord` 按 `spec.py` 更新文案；`directionTitle`、rawValue、顺序、强制深色名单不变。
3. 用 `art/Edition-*.svg` 覆盖对应 `Assets.xcassets/Edition-*.imageset/art.svg`。
4. `python3 scripts/verify-collection-contrast.py` 与 `python3 scripts/verify-swift-sources.py` 复核，Xcode 编译跑通。
