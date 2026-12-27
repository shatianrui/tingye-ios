# 听页 · 法式漫画贴纸主题与图标

四套精品主题：巴黎情书（`parisLove`）、左岸咖啡（`leftBankCafe`）、塞纳星夜（`seineNight`）、普罗旺斯假日（`provenceHoliday`）。

## 设计预览

- `index.html`：四套书房主题，高饱和法式配色、场景插画、漫画网点、法语气泡、小听贴纸与彩色书封。
- `previews/overview.png`：四主题总览。
- `icons/index.html`：四款 App 图标的大图与 67 / 48 / 34 px 小尺寸对比。
- `icons/svg/`：可编辑图标母版，仅供设计预览；其中字体引用不作为 App 生产资源。
- `icons/png/`：浏览器渲染的设计导出。

## 生产资源

正式资源位于 `Tingye/Resources/Assets.xcassets/`：

- `Edition-{parisLove,leftBankCafe,seineNight,provenceHoliday}.imageset/art.svg`：自包含静态主题插画，无外部字体、CSS 变量或 `<use>` 上下文依赖。
- `AppIcon-{ParisLove,LeftBankCafe,SeineNight,ProvenceHoliday}.appiconset/`：1024 × 1024、RGB、无 alpha 的正式图标 PNG。

选择四套新主题时自动使用对应备用图标；切换到其它主题时恢复主图标。macCatalyst 不支持时保持安全无操作。iOS 可能显示系统图标切换提示，这是系统行为。

本次只完成设计与源码接入，不将预览导出的 SVG 直接作为 App 图标，不修改现有用户阅读偏好或读听位置协议。
