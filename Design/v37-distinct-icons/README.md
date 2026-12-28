# 听页 · 九款独立主体 App 图标

本版取消共同的书本、「听」字、小听角标和对话框。九款图标分别使用独立主体、构图与轮廓，只通过主题色彩及阅读／听书语义建立联系。

| 设计 | 使用主题 | 生产资源 |
| --- | --- | --- |
| 耳机小听 | 赤陶书刊、苔庭、铅字、夜航共用 | 主 `AppIcon.appiconset` |
| 玫瑰情书与火漆封印 | 波尔多 `paperEdit` | `AppIcon-PaperEdit.appiconset` |
| 描金鸢尾钥匙 | 凡尔赛 `distantPeaks` | `AppIcon-DistantPeaks.appiconset` |
| 纸雕塞纳河桥 | 塞纳河 `swissGrid` | `AppIcon-SwissGrid.appiconset` |
| 弯月上的睡猫 | 午夜巴黎 `soundField` | `AppIcon-SoundField.appiconset` |
| 火箭钢笔 | 热血少年 `mangaShonen` | `AppIcon-MangaShonen.appiconset` |
| 爱心魔法星杖 | 少女星光 `mangaShojo` | `AppIcon-MangaShojo.appiconset` |
| 指纹放大镜与侦探帽 | 暗夜推理 `mangaNoir` | `AppIcon-MangaNoir.appiconset` |
| 黑胶唱片与撞色音响 | 波普涂鸦 `mangaPop` | `AppIcon-MangaPop.appiconset` |

此前的巴黎情书、左岸咖啡、塞纳星夜、普罗旺斯假日四套法式漫画贴纸图标保持 v35 设计。

## 文件

- `svg/`：九款可编辑矢量母版。
- `png/`：1024×1024、RGB、无 alpha 的导出图。
- `previews/overview.png`：大图、小尺寸与基础主题共用关系总览。
- `previews/overview-dark.png`：深色展示台预览。
- `index.html`：支持精品／漫画筛选和明暗展示台切换的本地预览。

## 安装与验证

`Design/render-app-icon-anime.py` 将本目录的九张 PNG 安装到主图标及八套对应备用图标，同时检查尺寸、RGB 与无 alpha。四套法式图标只验证、不覆盖。主题到备用图标的映射集中在 `Tingye/TingyeApp.swift` 的 `AppIconController`；四套基础主题返回 `nil`，使用更新后的主图标。

本机预览使用 Edge 文件模式，不依赖长期运行的本地服务器。生产包内的 `CFBundleAlternateIcons` 与实际 SpringBoard 切换仍需 Xcode 构建设备验收。
