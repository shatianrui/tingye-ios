# 漫画主题 × 4（tingye-ios）

浏览器打开 `preview.html` 即可预览 4 款漫画主题在「书库 / 阅读器 / 外观设置」中的效果。

## 四款主题（外观选择器「漫画 · 连环画」分区，NO.05–NO.08）

| 编号 | 名称 | rawValue | 特征 | 深色 |
|---|---|---|---|---|
| NO.05 | 热血少年 | `mangaShonen` | 象牙纸底 + 朱砂红 `#C42517`（v38），爆裂星形 + 放射速度线，拟声词「ドンッ!」，直角分格 | 否 |
| NO.06 | 少女星光 | `mangaShojo` | 樱粉纸底 + 桃粉 `#C22556`（v38），爱心对话框 + 星光闪烁，「キラッ☆」 | 否 |
| NO.07 | 暗夜推理 | `mangaNoir` | 墨夜底 `#0F0F16` + 侦探黄 `#FFC93C`（v38），对话框三点省略 + 放大镜 | **强制深色** |
| NO.08 | 波普涂鸦 | `mangaPop` | 明黄底 `#FFDF4E` + 普鲁士蓝 `#0F53A8`（v38），Ben-Day 网点 + 撞色块，「バンッ!」，直角面板 | 否 |

## 漫画装饰落点（只在 `AppThemeDirection.isManga` 时启用，不影响原有 8 款主题）

- **根背景** `paperBackground()`（TingyeApp 根视图等 14 处调用）：整页淡网点 `MangaHalftoneField` + 右上巨型拟声词水印 `MangaBackdropSfx`。
- **卡片** `glassCard` / `floatingPanel`：粗墨线描边（`ruleHeavy` 3.5pt）+ 错位实心墨影 + 右下网点角。
- **栏目标题** `ThemeSignature`：标题下粗墨线 + 速度线簇 `MangaSpeedTicks`。
- **书封** `BookCoverView`：分格边框 + 墨影；无封面时用漫画占位封面（拟声词泡 + 网点 + 黑体书名）。
- **主题选择器** `AppThemePicker`：新增「漫画 · 连环画」分区，选中时标题旁显示当前主题拟声词对话框；主题卡横幅为 `Edition-manga*` 插画（新增 4 个 SVG assets）。
- **文字阅读器** `ReaderChrome`：工具栏变粗墨线分格面板，阅读标题旁贴拟声词对话框 `MangaSpeechBubble`。
- **漫画阅读器** `ComicReaderView`：每页漫画镶白纸分格 + 粗墨线 + 墨影，背景网点 + 水印，顶栏标题旁拟声词泡。
- **字体**：标题 `Theme.display` 漫画款用 `.black`/`.heavy` 系统黑体；眉题 `Theme.masthead` 用粗等宽/黑体。

## 改动文件

- `Tingye/Theme.swift`：新增 4 个 `AppThemeDirection` case、调色板、度量、`isManga`/`sfxWord`、漫画装饰组件（`MangaSpeechGlyph` / `MangaHalftoneField` / `MangaHalftoneCorner` / `MangaSpeedTicks` / `MangaBackdropSfx` / `MangaSpeechBubble` / `mangaPanel`），并注入到共用修饰符。
- `Tingye/LibraryViews.swift`：主题选择器新增漫画分区。
- `Tingye/ReaderChrome.swift`：阅读器标题与工具栏的漫画化。
- `Tingye/ComicReaderView.swift`：漫画页分格边框与背景装饰。
- `Tingye/Resources/Assets.xcassets/Edition-manga{Shonen,Shojo,Noir,Pop}.imageset/`：4 张漫画插画（SVG）。

存储兼容：新主题 rawValue 直接落盘；旧值（含历史 `manga`）仍映射到原主题，`ReaderPaper` 不受影响。
