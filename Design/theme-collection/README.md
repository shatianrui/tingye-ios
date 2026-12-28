# 听页 · 主题体系（4 套基础 + 8 套精品 + 4 套漫画）

在「设置 → 外观」切换。4 套基础主题（赤陶书刊、苔庭、铅字、夜航）完整保留，精品主题与漫画主题通过同一套全局 `Theme` 组件应用到 App 自有界面。显示名与本地偏好分开，`app.uiDirection` 与 `reader.paper` 使用下表中的存储值。

## 4 套基础主题

| 主题 | 存储值 | 说明 |
| --- | --- | --- |
| 赤陶书刊 | terracotta | 默认主题，暖纸与赤陶强调 |
| 苔庭 | moss | 苔绿纸面与柔和圆角 |
| 铅字 | press | 紧凑锐角与经典铅字对比 |
| 夜航 | night | 始终深色夜间纸面与暖金点缀 |

## 8 套精品主题

| 主题 | 存储值 | 视觉与操作 | 兼容的旧偏好 |
| --- | --- | --- | --- |
| 波尔多 | paperEdit | 象牙信笺 + 赤褐酒红火漆（v38）；独立玫瑰情书与火漆图标 `AppIcon-PaperEdit` | letterpress、terracottaSteps、sakura、orbit |
| 凡尔赛 | distantPeaks | 奶油宫纸 + 古董描金鸢尾钥匙（v38）；独立鸢尾钥匙图标 `AppIcon-DistantPeaks` | mintGallery、pineWorkshop、glass、porcelain |
| 塞纳河 | swissGrid | 冷纸白 + 塞纳河蓝纸雕河桥（v38）；独立纸雕河桥图标 `AppIcon-SwissGrid` | cyanotype、grapeGallery、witch、film |
| 午夜巴黎 | soundField | 靛黑午夜纸 + 烛金，始终深色（v38）；独立弯月睡猫图标 `AppIcon-SoundField` | deepSpaceRadio、beeswaxRoom、pixel、manga |
| 巴黎情书 | parisLove | 蜜桃粉 + 鸢尾紫、情书火漆与邮票贴纸（v38）；自动使用 `AppIcon-ParisLove` | 新增 |
| 左岸咖啡 | leftBankCafe | 开心果绿 + 焦糖橙、雨棚咖啡馆（v38）；自动使用 `AppIcon-LeftBankCafe` | 新增 |
| 塞纳星夜 | seineNight | 午夜蓝 + 月光金、星夜河波，始终深色（v38）；自动使用 `AppIcon-SeineNight` | 新增 |
| 普罗旺斯假日 | provenceHoliday | 薰衣草紫 + 向日葵黄、田园明信片（v38）；自动使用 `AppIcon-ProvenceHoliday` | 新增 |

## 4 套漫画主题

| 主题 | 存储值 | 独立 App 图标 |
| --- | --- | --- |
| 热血少年 | mangaShonen | 火箭钢笔与爆炸速度线 `AppIcon-MangaShonen` |
| 少女星光 | mangaShojo | 爱心魔法星杖与双色飘带 `AppIcon-MangaShojo` |
| 暗夜推理 | mangaNoir | 侦探帽与指纹放大镜 `AppIcon-MangaNoir` |
| 波普涂鸦 | mangaPop | 黑胶音响与闪电贴纸 `AppIcon-MangaPop` |

四套基础主题共用 v37「耳机小听」默认图标。上述八套既有精品／漫画图标不使用共同的书本、「听」字、吉祥物角标或对话框；四套法式漫画贴纸图标保持 v35 设计。全部备用图标均为 1024×1024、RGB、无 alpha PNG。

读取旧界面偏好时解析对应新主题。用户主动选择后才写入新 ID，新安装仍默认赤陶书刊。未指定书架布局时，精品主题采用封面网格；无障碍字号优先使用列表。既有四套精品主题保持 v33 的存储值、顺序与迁移关系；新增法式漫画贴纸主题位于精品区第 5–8 位，漫画区编号顺延为 Ⅸ–Ⅻ。

四套法式漫画贴纸主题通过共享纸张、卡片、按钮、页眉、阅读工具、播放器、摘记、统计、设置、导入、书源与传书组件落实到 App 自有界面。选择时同步对应备用 App 图标，切换到其它主题恢复主图标；不支持备用图标的平台安全无操作。系统文件选择、分享、权限与身份验证界面维持原生，真实书封、出版物图片和用户标注保持原色。

正文采用实色纸面，纯文本与可重排 EPUB 共用阅读颜色，单独选择的纸色继续优先。旧版手选纸色以「原选纸色」显示，保留原始日夜配色，重新选择后退出列表。固定版式出版物保留原页面。

本地运行 `python3 scripts/verify-collection-contrast.py` 检查 Swift 中的明暗配色，运行 `python3 scripts/verify-swift-sources.py` 检查 Xcode target 源文件清单。法式贴纸设计见 `Design/v35-french-stickerbook/README.md`；九款独立主体图标与生产安装说明见 `Design/v37-distinct-icons/README.md`。
