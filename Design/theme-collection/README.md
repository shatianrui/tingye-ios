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

| 主题 | 存储值 | 视觉与操作 | 兼容的旧偏好 |
| --- | --- | --- | --- |
| 纸上 | paperEdit | 陶橙色主键、墨线插画、宋体与纸面细线 | letterpress、terracottaSteps、sakura、orbit |
| 远岫 | distantPeaks | 山水背景、圆角分组、居中章题 | mintGallery、pineWorkshop、glass、porcelain |
| 声场 | soundField | 听书主键前置、声纹、醒目的当前句 | deepSpaceRadio、beeswaxRoom、pixel、manga |
| 折线 | swissGrid | 蓝白直角分栏、几何插画、章号与橙色听书键 | cyanotype、grapeGallery、witch、film |

读取旧界面偏好时解析对应新主题。用户主动选择后才写入新 ID。新安装仍默认赤陶书刊。未指定书架布局时，纸上和折线采用网格，远岫和声场采用列表。无障碍字号优先使用列表。

真实书封优先；正文采用实色纸面，纯文本与可重排 EPUB 共用阅读颜色，单独选择的纸色继续优先。旧版手选纸色以「原选纸色」显示，保留原始日夜配色，重新选择后退出列表。固定版式出版物保留原页面。

本地运行 `python3 scripts/verify-collection-contrast.py` 检查 Swift 中的明暗配色，运行 `python3 scripts/verify-swift-sources.py` 检查 Xcode target 源文件清单。
