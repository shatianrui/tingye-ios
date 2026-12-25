# v33 「浪漫主义 · Romantisme」— 四套精品主题重设计

法国浪漫主义（Hugo / Musset / Chateaubriand 一脉）：象牙与奶油纸面、酒红 / 古董金 / 塞纳河蓝主色、宋体衬线大标题、花饰（fleur）徽章与描金发丝线、胶囊按钮与柔和圆角。午夜巴黎保持始终深色。

存储 ID 不变（`paperEdit` / `distantPeaks` / `swissGrid` / `soundField`），旧偏好迁移、已保存纸色与书库布局不受影响；仅显示名、配色、度量、插画与主题化装饰全面更换。

## 四套主题

| 主题 | 存储值 | 英文标识 | 日间主色 | 夜间主色 | 气质 |
| --- | --- | --- | --- | --- | --- |
| 波尔多 | paperEdit | Bordeaux | 象牙纸 `#F6EFE3` + 酒红 `#7A2E3C` | 深茄纸 `#211A20` + 玫瑰红 `#E493A3` | 玫瑰与信纸 |
| 凡尔赛 | distantPeaks | Versailles | 奶油纸 `#FAF5E9` + 古董金 `#7A5A16` | 暖墨纸 `#1B1917` + 亮金 `#E3C878` | 鸢尾花与描金 |
| 塞纳河 | swissGrid | La Seine | 冷纸白 `#F7F9FB` + 河蓝 `#2E4E8F` | 墨蓝 `#121826` + 淡河蓝 `#9DB9EC` | 河畔副刊 |
| 午夜巴黎 | soundField | Minuit à Paris | 始终深色：深紫黑 `#14101B` + 烛金 `#E8C26A` | 同左 | 烛光午夜 |

## 设计令牌（与 Tingye/Theme.swift 一一对应）

- **圆角**：paperEdit 14 / distantPeaks 18 / swissGrid 10 / soundField 22；四套精品主题按钮统一胶囊（28）。
- **字体**：四套的眉题（masthead）与大标题（display）统一为宋体 `NotoSerifCJKsc-Regular`；界面正文仍为系统字体。
- **氛围底纹**：精品主题整页叠加纯矢量 `RomanticBackdrop`——菱形暗纹点阵（`RomanticDamaskField`，Canvas 绘制）、中心微亮纸面晕影、双花饰水印（右下 460pt + 左上 190pt）、四角卷草弧线，零图片资源；环境层 `RosePetalsView` 飘落花瓣（午夜巴黎保留萤火虫）。
- **全软件装饰密度对标漫画主题**：法文 motto 徽章 `RomanticMottoBadge`（Amour fou / Joie de vivre / Lumière / Bonne nuit）出现在外观区标题、阅读章题与书架空状态；扉页角标 `RomanticNumeralBadge`（Ⅰ–Ⅳ）替代漫画的「第01話」签。
- **装饰**：品牌徽章为十二瓣花饰 `EditionBloom`（酒红 / 古董金 / 河蓝 / 烛金）；栏目标题下为居中「发丝线 — 花饰 — 发丝线」分隔（`FleuronDivider`）；卡片为鎏金双线画框 + 四角 L 形角饰（`CornerOrnaments`）；主按钮为渐变实底 + 内缘金线；占位封面内嵌烫金框；进度条末端菱形金珠；页眉眉题两侧翼线；外观选择器与扉页使用罗马数字编号（Ⅰ–Ⅳ）；扉页卡片双线画框；插画带角部卷草花饰。
- **插画（轻量矢量）**：`Edition-{paperEdit,distantPeaks,swissGrid,soundField}.imageset/art.svg` 重绘为单文件 SVG 徽章插画——玫瑰、鸢尾花、河波落日、星月玫瑰，共约 8 KB（原 PNG 四张约 73 KB），分辨率自适应，`UIImage(named:)` 直接可用。
- **无封面占位封**：拼贴 / 色块 / 版式 / 声波四款占位封全部换用新主题色。
- **阅读纸面**：`ReaderPaper.resolve` 四套日/夜五元组与界面令牌同步更新。
- **WiFi 传书页**：四套主题共用浪漫主义 CSS——宋体眉题 + 金色菱形饰块、发丝线圆角卡片。

## 落地范围（软件每一处，整体重做而非修补）

v33 不再沿旧骨架叠改：四套精品主题共用**同一套全新版式语言**，全部以 `collectionIndex != nil` 一条路径统一实现，仅配色 / 插画 / 罗马编号随主题变化。按主题散落的旧分叉（凡尔赛居中章题、塞纳河直角菜单、波尔多竖排扉页、午夜声纹面板等）已全部删除并入统一设计。

- 书库：统一封面网格 + 花饰编号列表、统一居中扉页舞台（插画居中 / 衬线书名 / 引文缀后）、迷你播放器统一鎏金胶囊
- 阅读器：统一居中章题与字距、跟读当前句统一柔底金条（午夜巴黎为烛金高亮）
- 听书页、设置与外观选择器、阅读排版、WiFi 传书网页、统计、导入与书源：全部经 `Theme` 令牌生效
- 真实封面与原书插图保持原色。

## 验证

- `python3 scripts/verify-collection-contrast.py`：216/216 文本对比度 ≥ 4.5:1，42/42 功能边界 ≥ 3:1。
- 单元测试 `NativeCoreTests` / `ReadiumPreferencesTests` 与 UI 测试断言已同步新显示名与新色值（需在 Xcode 模拟器跑全套）。
