# 听页 · 主题体系（4 套基础 + 4 套精品）

在「设置 → 外观」切换。4 套基础主题（赤陶书刊、苔庭、铅字、夜航）完整保留，4 套精品主题支持日间与夜间配色。显示名与本地偏好分开，`app.uiDirection` 与 `reader.paper` 使用下表中的存储值。

## 4 套基础主题

| 主题 | 存储值 | 说明 |
| --- | --- | --- |
| 赤陶书刊 | terracotta | 默认主题，暖纸与赤陶强调 |
| 苔庭 | moss | 苔绿纸面与柔和圆角 |
| 铅字 | press | 紧凑锐角与经典铅字对比 |
| 夜航 | night | 始终深色夜间纸面与暖金点缀 |

## 4 套精品主题

| 主题 | 存储值 | 配色 · 字体 · 圆角 | 组件与布局 | 兼容的旧偏好 |
| --- | --- | --- | --- | --- |
| 云笺 Mist Glass | paperEdit | 雾白 #F4F3FA / 夜 #0E0F1C，靛紫 #5048D6，蜜桃点缀；粗无衬线标题；卡片 26、胶囊按钮 | 三色柔光画布、毛玻璃卡片与浮动迷你播放器、渐变主键与进度 | letterpress、terracottaSteps、sakura、orbit |
| 手帐 Kraft Notebook | swissGrid | 牛皮纸 #EADFC8 / 夜 #24221E，钢笔蓝 #2E4C9C，朱红与荧光黄；楷体（LXGW 文楷）标题与正文；卡片 6、按钮 10 | 点阵画布、墨线描边与 3pt 硬投影、和纸胶带、圆形贴纸、便签书卡（默认网格） | cyanotype、grapeGallery、witch、film |
| 声浪 Vinyl Night | soundField | 梅子黑 #130E16（插画底板始终深色）/ 浅色奶油 #F6EFE7，珊瑚 #FF7A5C，青柠点缀；特粗无衬线标题；卡片 22、胶囊按钮 | 听书优先、黑胶唱片与声纹、等宽数字、浮动珊瑚迷你播放器 | deepSpaceRadio、beeswaxRoom、pixel、manga |
| 青瓷 Celadon Song | distantPeaks | 月白 #E8EEEA / 夜 #111C1B，天青 #3A6862，金线 #B0915A；宋体标题；卡片 4、题签 2 | 发丝线代替阴影、金线题签、竖排书脊（默认）、居中章题与印章 | mintGallery、pineWorkshop、glass、porcelain |

存储值沿用旧版精品主题 ID，已选旧精品主题的用户升级后直接进入对应的新主题，正文纸色同样跟随。读取旧界面偏好时解析对应新主题。用户主动选择后才写入新 ID。新安装仍默认赤陶书刊。未指定书架布局时，手帐采用网格，青瓷采用竖排书脊，云笺和声浪采用列表。无障碍字号优先使用列表。

主题通过 `Theme` 令牌作用于全局：页面画布（`paperBackground` / `editorialList`）、卡片（`glassCard` / `Card`）、主次按钮、筛选签、进度条、章节标题装饰（`ThemeSignature`）、导航栏标题字体、迷你播放器、阅读工具层、听书页当前句与封面外框、统计图、WiFi 传书网页。

真实书封优先，主题只改变封面外框（玻璃框、胶带、唱片封套、金线），不替换为色块；无封面书籍使用随主题着色的占位封。正文采用实色纸面，纯文本与可重排 EPUB 共用阅读颜色，单独选择的纸色继续优先。旧版手选纸色以「原选纸色」显示，保留原始日夜配色，重新选择后退出列表。固定版式出版物保留原页面。

本地运行 `python3 scripts/verify-collection-contrast.py` 检查 Swift 中的明暗配色，运行 `python3 scripts/verify-swift-sources.py` 检查 Xcode target 源文件清单。
