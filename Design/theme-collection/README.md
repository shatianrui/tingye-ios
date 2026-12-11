# 听页 · 主题体系（4 套基础 + 8 套精品）

在「设置 → 外观」切换。4 套基础主题（赤陶书刊、苔庭、铅字、夜航）完整保留，8 套 Stitch 精品主题支持日间与夜间配色。显示名与本地偏好分开，`app.uiDirection` 与 `reader.paper` 使用下表中的存储值。

## 4 套基础主题

| 主题 | 存储值 | 说明 |
| --- | --- | --- |
| 赤陶书刊 | terracotta | 默认主题，暖纸与赤陶强调 |
| 苔庭 | moss | 苔绿纸面与柔和圆角 |
| 铅字 | press | 紧凑锐角与经典铅字对比 |
| 夜航 | night | 始终深色夜间纸面与暖金点缀 |

## 8 套精品主题

| 主题 | 存储值 | 风格标识 |
| --- | --- | --- |
| 活字刊 | letterpress | Letterpress Atelier · 棉纸报头 · 朱砂印章 |
| 琥珀书房 | beeswaxRoom | Amber Study · 暖烛柔光 · 拉丝金匣 |
| 蓝晒典藏 | cyanotype | Cyanotype Herbarium · 普鲁士蓝 · 标本索引 |
| 暮色画廊 | grapeGallery | Velvet Salon · 珠光粉瓷 · 丝绒深紫 |
| 青松茶室 | pineWorkshop | Kyoto Pine Pavilion · 深松漆面 · 青瓷禅意 |
| 暖陶辑 | terracottaSteps | Anthropic Editorial · 暖燕麦纸 · 克制陶土 |
| 晨雾琉璃 | mintGallery | Frosted Celadon Glass · 晨雾磨砂 · 液态琉璃 |
| 星轨电台 | deepSpaceRadio | Midnight Observatory · OLED 星轨 · 紫金声学 |

真实书封优先；正文采用实色纸面，纯文本与可重排 EPUB 共用阅读颜色，单独选择的纸色继续优先；固定版式出版物保留原页面。

本地运行 `python3 scripts/verify-collection-contrast.py` 检查 Swift 中的明暗配色，运行 `python3 scripts/verify-swift-sources.py` 检查 Xcode target 源文件清单。
