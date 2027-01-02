# 听页 · 原生 iOS / Mac Catalyst

纯 Swift / SwiftUI 本地阅读应用，听书作为辅助能力，最低 iOS 17。

## 界面主题

在「设置 → 外观」预览并选择 16 套 v39 主题：

- **基础**：宣纸朱印、竹影青瓷、墨白、夜读灯。
- **精品 · 法式浪漫**：吉维尼睡莲、香榭香氛、蔚蓝海岸、歌剧魅影。
- **精品 · 法式贴纸**：蒙马特画室、晨间面包坊、国庆烟火、诺曼底海风。
- **漫画**：机甲出击、魔法少女、赛博霓虹、四格日常。

**夜读灯、歌剧魅影、国庆烟火、赛博霓虹始终使用深色**；其余主题支持日间与夜间配色。四套基础主题共用「耳机小听」默认图标，其余 12 套在支持备用图标的 iOS 设备上使用与新插画相符的独立图标。主题与纸色的存储 ID 不变，无需迁移；「跟随主题」使用新配色，单独选择的纸色、浅色纸面开关、字体和书库布局仍各自生效，退役纸色保留原配色。

用 `python3 scripts/verify-collection-contrast.py` 检查生产配色及主题资源。若需要从 `Design/v39-all-new-themes/art/` 重新生成资源，安装 librsvg 的 `rsvg-convert`（并准备中文和日文字体），运行 `python3 scripts/install-v39-theme-art.py`。实际图标打包和切换需在 Xcode 构建后验收。

主题应用到书库与详情、文字／EPUB／PDF／漫画阅读工具、播放与声音设置、摘记和专注、统计、导入和远程书源、WiFi 上传网页、备份恢复、隐私和应用锁。系统文件选择、分享、身份验证与音频输出使用原生界面。真实封面与原书插图使用原色。

当前工程版本为 **1.26.0 · Build 243**。自动上传工作流会根据 App Store Connect 已用编号选择实际构建号，以对应源码提交和 Apple 回执为准。上传成功不等于已完成处理或可安装。

文字书、PDF 和漫画阅读页共用顶栏、进度区及「导航」「显示」入口。轻点正文呼出工具；导航按内容打开目录、页码或漫画缩略图，显示设置保留各格式实际支持的选项。PDF 可在「显示」中切换原版页面与文字阅读，漫画可调整阅读方向。所有文字书（EPUB、FB2、MOBI/AZW3、TXT、DOCX、HTML、Markdown）由 Readium 统一排版，PDF 原版页面用 PDFKit，漫画用图片阅读器；读听位置独立保存，延续[阅读优先改动与兼容说明](docs/READING-FIRST.md)。

有可朗读正文时，轻点「听书」只展开底栏，不会自动播放。可从当前内容开始或继续上次听到的位置；收起不暂停。语速、声音、定时和完整播放器共用，能同步定位原句时才显示「跟读」。PDF 原版只播放、不跟读；漫画和没有文字层的扫描 PDF 保留本页文字识别，不显示整本听书入口。

朗读跟读把章节、句子与逐字光标作为一个原子快照发布，避免自然换句时回发旧句起点或把旧字偏移套到新句。EPUB 同页换句只更新高亮，页末翻页统一为单一导航入口；显式「回到朗读」仍可向前或向后定位。听书页长句的逐字滚动不再反复启动被下一字打断的动画。读听位置与手动阅读偏好保持不变。

## 当前重设计与导入回归

本次基于良好 IPA 的实际构建提交 `readium-engine@18481af8008b27266af661b03bf16cf5b10e07a0`，全新设计，不使用废弃 v30/PR15 UI 或资源。新界面是暖纸、炭字与克制陶土的非官方 Anthropic-inspired 方向，保留 Readium 正文 CSS、格式路由、Locator、进度、迁移及依赖。

- [147 项全界面覆盖与真实状态](docs/ANTHROPIC-REDESIGN-COVERAGE.md)
- [设计系统与逐模块实现说明](docs/ANTHROPIC-INTERFACE.md)
- [本地导入回归、源码失败模式、测试与 provider 待验收矩阵](docs/LOCAL-IMPORT-REGRESSION.md)
- [无签名构建、来源 SHA 和发布门槛](docs/UNSIGNED-IPA.md)

**测试与发布状态必须按提交区分。** 某构建上传成功不代表后续改动已经通过测试。`Tests` 默认运行 smoke，定时任务运行 full；内部 TestFlight 发布候选要求单元测试与 full UI 均成功。新增测试源码或静态检查不等于模拟器、真机或提供方验收通过。

历代版本的上传、验收与设计记录见[发布与设计历史](docs/RELEASE_HISTORY.md)。

## 当前实现与设计基线

当前本地 UI 使用全新纸面组件、中文编辑式标题、自适应操作行与语义状态，详见[本次设计实现](docs/ANTHROPIC-INTERFACE.md)。下述 v29 及更早段落保留为历史结构背景，不代表本次外观或验收结果。图标与营销资产按本阶段指令保留，未生成新资产。

**v29「书房」（1.25.0（133））**：取消底栏三页签，改为单一导航；打开 App 直接回到上次在读的书与阅读位置（阅读器即首页），书库作为根页面（书库抽屉的内容本体），「我的」的统计、书摘与设置经书库页的工具栏入口进入。专注会话、读完收尾、摘记统一、设置单目录五组与本地导出整库亦已落地；旧三页签结构（RootView / NowView）与编译开关回退已于构建 133 删除，如需回退请回到构建 132 及更早的提交。数据层与既有功能行为不变。详见 [v29「书房」设计文档](Design/v29-study/DESIGN.md)。

以下为现行（1.25.0）结构的行为说明：单一导航、打开直达在读的书、书库为根页面、「我的」经书库页入口到达；下文沿用 **此刻 / 书库 / 我的** 旧称呼分节描述各部分行为。

- **此刻**：续读主卡、最近在读、今日阅读与连续天数、待读清单。主操作始终为「开始阅读 / 继续阅读」，按实际阅读记录选书，不因上次听书或另一书正在播放而改为听书主入口；听书保留为次要操作。首页今日阅读与连续天数只取阅读会话，是纯阅读数字，不混入仅听音频的时间。
- **书库**：点书默认翻开正文，列表显示阅读百分比、所在章节或漫画页码及最近阅读日期，最近排序只使用阅读记录；听书保留在书籍菜单。搜索、添加与整理、书籍 / 漫画切换、独立筛选 / 排序 / 显示方式及详情继续可用。搜索时收起页首与类型栏，小屏键盘上方可操作结果。隐藏书籍入口归「更多」。新用户默认列表，已有网格 / 列表选择保持；辅助功能大字号使用列表，格式说明收在空态与导入面板。
- **我的**：本月读听概览、阅读足迹、我的书摘、今日摘句与独立设置页。阅读足迹保留日 / 周 / 月 / 年 / 全部、读听分类、阅读目标、逐次记录和导出；设置保留阅读排版、字体、声音与朗读、外观、传书、备份及更多选项。
- **听书**：完整听书页保留书籍封面、钴蓝朗读状态与跟读句、句子进度、圆形播放键及「回到原文」。常用工具为「目录 / 语速 / 声音 / 定时」，音频输出在声音设置。进度按「本章第 X / Y 句」显示，剩余时间为**估算**，可拖动句子进度。大字号 / 低高度窗口保持播放与跳句可用；底部迷你播放器采用中性辅助样式，展开与播放相互独立，结束听书另行确认。
- **阅读**：正文工具固定「目录 / 排版 / 摘记 / 更多」，「摘记」直达本书划线与笔记。「更多」提供书内搜索、日夜纸色和辅助听书；选择「从当前阅读位置听」后留在正文，不自动跳到播放器，完整听书控制需主动打开。阅读与听书分别保存位置；正常翻章只定位正文，主动跟随朗读时正文随之定位。书内搜索保留同一章节的多处命中，全书最多显示前 200 处，并可逐处跳转。原书图文保留出版物图片、表格与内容结构；顶部导航和底部菜单覆盖正文显示，开合时保持正文视口、分页与阅读位置，原书图文同步保持位置，PDF 同时保持页内位置与缩放。新安装默认系统字体，保存的字体和独立纸色不重置，默认纸色为米宣。排版面板可在米宣、麦笺、松雾、云蓝、灰陶、海墨、烛夜和陶土纸之间切换。浅纸可跟随应用明暗或开启「浅纸常亮」，海墨和烛夜始终使用深色。PDF 原页保留内容原色，页外画布随纸色切换；漫画继续使用独立图片阅读器。
- **反馈**：普通成功用可关闭的非阻断提示；导入记录逐项状态、成功数和失败原因，失败可重新选择文件。删除、还原等破坏性操作仍需确认。提示消失后可在导入面板查看最近结果。
- **无障碍**：关键标题、按钮、页签与说明跟随 Dynamic Type，避免自定义字体重复缩放；最大字号阅读工具面板可滚动，顶部返回入口保持可达。封面与主题小字对比度有自动化断言；主要图标操作至少 44pt；支持系统「减少动态效果」。

## 数据与服务边界

- 没有听页账号或自有服务器。书籍、进度、书摘、统计保存在本机。
- 使用单一 5 秒计时时钟：前台正文可见时，边听边读只计阅读；离开正文或进入后台后，实际播放的音频计为听书。同一时段不重复累计，首页只展示纯阅读记录。
- 系统声音可离线朗读。智谱 GLM、MiniMax、Microsoft Azure、ElevenLabs 使用用户自己的密钥由设备直连；也可配置兼容 OpenAI `/audio/speech` 的自定义 TTS 服务。密钥存 Keychain，自建服务可按其要求不填密钥。
- 云朗读会发送当前句及少量预取句子；试听也会联网，费用由服务商决定。不会把示例测试或本地估算声称为付费云语音实听验收。
- iCloud Drive **手动快照**备份书籍、资源、阅读位置、独立听书位置和书摘；恢复前校验并确认，只替换对应书籍，其余保留。听书位置平时保存在本机，手动快照可将其带出并恢复。
- iCloud 键值存储**只自动同步阅读位置**，不自动同步听书位置或传输书籍；两台设备需要各自持有相同书籍。上传 / 到达时间由系统决定，不保证即时同步。
- 隐藏书籍与应用锁通过系统生物识别或设备密码验证。
- 锁屏使用系统「正在播放」，**没有实时活动 / 灵动岛自定义扩展**。

## 支持能力与限制

| 能力 | 范围 |
| --- | --- |
| 导入 | TXT、EPUB、MOBI / AZW / AZW3、FB2、PDF、HTML、Markdown、DOCX、CBZ / 图片 ZIP、听页备份 JSON |
| 传书 | 系统文件、WiFi 传书、WebDAV、OPDS、应用内 SMB 连接与浏览导入 |
| 阅读 | Readium 文字排版、PDFKit 原版页面、漫画、目录、搜索、书签、划线笔记、原书图文、字体导入、八种纸色 |
| 听书 | 变速、逐句定位、跟读、睡眠定时、锁屏控制、云语音预取、分角色音色（Beta） |
| 统计 | 日 / 周 / 月 / 年 / 全部、阅读目标、逐次记录、导出 |

限制：不支持 DRM、RAR / CBR 和扫描 PDF 的 OCR 朗读。导入不设固定文件大小、解压资源、正文字数或章节数上限，实际可打开规模受设备可用存储与内存影响。单个 HTML／XHTML 章节资源超过 4 MiB 时仍可读原文，但只提供近似定位，跳过简繁转换，并保留上一处已保存的阅读位置。复杂出版物 CSS、固定版式和跨章节锚点不保证完整复刻。

书库「全文搜索正文」按章节显示命中。点选结果直接跳到该章首处匹配，PDF 原版阅读模式下跳到命中页。取消文件导入会停止支持取消的解析步骤，已保存入库的书不受影响。

无 DRM 的 MOBI / AZW3（含 KF8）导入时借 foliate-js 的解析器转成带样式与插图的 HTML 章节，FB2 导入时保留标题、强调与插图；二者与 EPUB、TXT 等一样由 Readium 排版，支持跟读高亮与标注。MOBI / AZW3 / FB2 原件仍保留；旧版导入的书首次打开时优先按原件重新整理，进度与标注按锚点迁移，旧 Kindle 书的全书比例进度会在转换后换算成新章句。没有原件但仍有文字快照的书可继续阅读文字版本。

位置协议仍为「章 + 句子序号」，没有改成字符偏移。阅读位置与听书位置分别保存，新增字段可选，旧目录与旧快照仍可解码。旧共享进度无法重建两条历史分支，因此保留原位置，并作为首次听书的回退位置；之后分别更新。跨端 `BackupPacket v2` 仍承载阅读位置，独立听书位置由本机目录及手动 iCloud 快照的可选字段保存，详见[兼容说明](docs/READING-FIRST.md)。

本机书库：`Documents/TingyeNative/<owner>/Books`。`owner` 是 `guest` 或迁移保留的旧账号目录名，不是新账号系统。

## 构建与测试

打开 `Tingye.xcodeproj`，选择 `Tingye` scheme。Swift Package Manager 锁定 ZIPFoundation 0.9.20、Pow 1.0.6 与 SMBClient 0.3.1，不需要 Node、CocoaPods 或 React Native。

```sh
# 核心测试 + UI 流程回归（设备名称按本机运行时调整）
xcodebuild -project Tingye.xcodeproj -scheme Tingye \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -parallel-testing-enabled NO test

# 仅核心测试
xcodebuild -project Tingye.xcodeproj -scheme Tingye \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -only-testing:TingyeTests test

# Mac Catalyst 编译，不签名、不上传
xcodebuild -project Tingye.xcodeproj -scheme Tingye -configuration Debug \
  -destination 'generic/platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO build
```

- `TingyeTests/NativeCoreTests.swift`：导入、存储、备份恢复、进度合并、语音、文字安全、主题对比度、动作语义和导入反馈；原书图文还覆盖字体与纸色、图片比例、分页、阅读位置恢复和视口变化后的句子可见性。
- `TingyeUITests/DesignFlowTests.swift`：首页首屏与搜索、书库整理 / 详情 / 独立筛选排序、播放器句子拖动与暂停、朗读状态、最大字号与横屏、混合导入、阅读四键 / 日夜、读听定位分离、迷你播放器与结束确认、设置返回路由。原书用例等待 WebView 内的真实章节标题、段落和插图图注可见后再检查排版与跳章。
- UI 测试通过 `-ui-fixture` 使用临时书库、关闭同步并强制系统声音，**不改用户书库、不调用付费接口**。这些入口只编译到 Debug。
- `-uireview <场景>` 仍可用于人工走查；配合 `-ui-fixture` 检查长书名、长句；通过模拟器系统字号或启动参数 `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL` 检查最大辅助功能字号（包括弹出的 sheet）。不加 `-ui-fixture` 时会使用模拟器现有书库。
- `-ui-fixture -ui-showcase` 可使用公版节选、示意书封和模拟阅读记录进行视觉走查；只在 Debug 的临时书库中生效，不代表用户实际阅读记录。`reader-original` 与 `reader-pdf` 场景另有真实图文结构及 PDF 数据样本，避免用纯文字替代原文渲染器。
- 测试结果按提交区分：本地或 CI 通过的范围以对应结果包为准。历史版本的验收数字见[发布历史](docs/RELEASE_HISTORY.md)，未覆盖项目见[验收清单](docs/ACCEPTANCE.md)。模拟器与离线测试不能代替真实语音、蓝牙、来电和跨设备 iCloud 验收。

`create-project.rb` 是工程重建辅助脚本，日常开发无需执行；重建后仍须审查签名、资源及 Xcode 构建配置差异。发布版本和构建号只有在准备实际归档时才递增。

## 当前数据、恢复与交付检查

- 本机书库位于 `Documents/TingyeNative/<owner>/Books`。恢复先校验、确认和暂存，再替换对应书籍；失败保留现有书库。旧目录、旧备份及缺少新增可选字段的快照继续可解码。隐私统计导出仅含当前可见书目与同口径日归档，不含隐藏书名或 ID，临时导出文件在分享结束后清理。
- UI smoke 包含 TXT、原书、PDF 阅读菜单布局，以及章节导航和听书结束确认；full 运行全部 UI 测试。实际 profile 写入 `TestResults/ui-profile.txt`；断言失败不重试，仅有的启动环境重试保留两次日志与结果包。
- GitHub Actions 的 `Internal TestFlight` 用两台 Mac 并行准备模拟器和编译测试。第一台先跑单元测试，再跑一组耗时较长的 UI 用例，结果在 `unit-test-results`。第二台跑其余 UI 用例，结果在 `ui-test-results`。两边都通过才会签名上传。手动运行时勾选 `tests_only` 可只测耗时，跳过签名、上传和分组。新增 UI 用例默认在第二台运行。若耗时失衡，可按两份 `ui-tests.log` 调整 `scripts/ci_run_simulator_tests.sh` 的 `select_ui_part` 清单。
- 两个 IPA 工作流生成 `sizes.json` / `sizes.md`，记录实际完整 IPA、未压缩 App 内容及每个内置字体大小；TestFlight 保留 Xcode 实际生成的 App Thinning 报告，未生成则明确记录，不估算下载量或节省量。
- 暂不裁字形或子集化内置字体：离线任意文本、旧字体偏好与 OFL 修改版/保留字体名义务需要先验证。无签名 `--slim-fonts` 只是移除两个可选 LXGW 文件并使用既有回退，不是 TestFlight 子集化，不声称实测节省。
- `.gitignore` 排除签名目录、证书、私钥、描述文件和 keychain，但正常 `.entitlements` 源码仍跟踪；CI 在测试前检查已跟踪签名文件。

```sh
node scripts/test-release-hygiene.js
python3 scripts/test_testflight_simulator.py
python3 scripts/report-bundle-sizes.py --ipa path/to/Tingye.ipa --output build/BundleSizes/sizes.json
```

## 主要文件

| 路径 | 职责 |
| --- | --- |
| `Tingye/Theme.swift` | 颜色、字体、按钮、封面、阅读纸色与动效策略 |
| `Tingye/TingyeApp.swift` | 导航、迷你播放器、反馈容器、Debug 走查入口 |
| `Tingye/ShelfView.swift` | 搜索整理、导入选择器与逐项结果 |
| `Tingye/PlayerView.swift` / `SpeechPlayer.swift` | 听书界面 / 播放与合成 |
| `Tingye/AppModel.swift` / `Models.swift` | 书库协调、行为记录、导入反馈与数据模型 |
| `Tingye/ReaderView.swift` / `Tingye/Readium/` | PDF 原版与文字阅读 / 文字书统一排版（Readium） |
| `Tingye/MobiConverter.swift` | MOBI / AZW3 → HTML 章节（foliate-js 解析器，隐藏 WebView） |
| `Tingye/ReaderAnnotations.swift` / `ComicReaderView.swift` | 划线笔记 / 漫画阅读与缩略图 |
| `Tingye/ICloudBackup.swift` | 快照、还原事务、进度同步 |

## 文档与许可

- [当前 Figma：听页品牌与 iOS UI 重设计](https://www.figma.com/design/dYtodq4gYGkOJw1EPODDMY?node-id=16-22)
- [阅读优先：1.24.0（122）改动与兼容说明](docs/READING-FIRST.md)
- [历史余白设计规范](Design/v19-margin/DESIGN.md)
- [交互基线：专注版设计规范（方案 B）](Design/v15-focus/DESIGN.md)
- [上一轮可用性修订记录](Design/v14-editorial/USABILITY.md)
- [核心链路与真机验收清单](docs/ACCEPTANCE.md)
- [发布与旧设计历史](docs/RELEASE_HISTORY.md)

示例书籍为公开作品节选。思源宋体、思源黑体、霞鹜文楷与霞鹜新晰黑的 OFL，以及 ZIPFoundation、SMBClient 等依赖的许可随 App 资源附带。UI 与业务代码为 Swift，原书图文使用系统 WKWebView，不依赖外部网页运行时。
