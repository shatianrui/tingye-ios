import UIKit

/// Render imported book documents with Apple's native WebKit, with book scripts and network access disabled.
enum OriginalDocument {
    static func sanitized(_ source: String) -> String {
        var result = source.replacingOccurrences(of: #"(?is)<a\b[^>]*class\s*=\s*["'][^"']*restored-source-link[^"']*"[^>]*>.*?</a\s*>"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?is)<(script|head|iframe|object|form|noscript)\b[^>]*>.*?</\1\s*>|<!--.*?-->"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?is)<![^>]*>|</?html\b[^>]*>|<(meta|link|base|embed|input|button)\b[^>]*>"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?i)\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#, with: "", options: .regularExpression)
        return result
    }
    /// 由正文纯文本生成原书图文 HTML：与文本模式同源，两种模式下的句级高亮与进度天然一致。
    static func fromText(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return escaped.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { "<p>\($0)</p>" }
            .joined()
    }
    /// 书内图片保留 `tingye-resource:` 引用，由显示端按需解析：
    /// 不再把整本书的 base64 逐个替换进每章 HTML（多图书籍每次翻章要做几百次全文替换、生成十几 MB 的页面）。
    /// EPUB 是 XHTML，常见 `<span id="x"/>` 这类自闭合写法；按 HTML 解析时它们不会闭合，
    /// 会把后面的正文与插图层层包进去（数百层嵌套），导致插图压住文字、排版变慢。补全为成对标签。
    static func closingSelfClosedTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"(?i)<(?!(?:area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)[\s/>])([a-z][a-z0-9:-]*)(\s[^<>]*?)?\s*/>"#, with: "<$1$2></$1>", options: .regularExpression)
    }
    /// `paper` 是阅读页纸色（WebView 透明，露出纸色）：页面脚本据此修正书籍样式写死的低对比文字颜色。
    static func html(_ source: String, css: String, color: String = "#17233A", background: String = "#F6F0E4", paper: String = "#F6F0E4", preferences: ReaderPreferences = .init(), accent: String = "currentColor") -> String {
        var html = source.replacingOccurrences(of: #"(?is)<(script|iframe|object|embed|form|base)\b[^>]*>.*?</\1\s*>|<(script|iframe|object|embed|form|base|meta)\b[^>]*\/?>"#, with: "", options: .regularExpression)
        html = html.replacingOccurrences(of: #"(?i)\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#, with: "", options: .regularExpression)
        html = closingSelfClosedTags(html)
        let styles = css.replacingOccurrences(of: "</style", with: "", options: .caseInsensitive)
        let fontFamily: String = {
            if preferences.font == "system" { return "-apple-system, BlinkMacSystemFont, \"PingFang SC\", sans-serif" }
            if preferences.font == "kai" { return "\"LXGWWenKaiLite-Regular\", \"Kaiti SC\", serif" }
            if preferences.font.hasPrefix("custom:") {
                let name = String(preferences.font.dropFirst(7)).replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\\", with: "")
                return "\"\(name)\", \"NotoSerifCJKsc-Regular\", serif"
            }
            if let registered = ReaderPreferences.bundledFonts[preferences.font] {
                let fallback = ["hansans", "xixihei"].contains(preferences.font) ? "sans-serif" : "serif"
                return "\"\(registered)\", \(fallback)"
            }
            return "\"NotoSerifCJKsc-Regular\", \"Songti SC\", serif"
        }()
        let fontSize = Int(preferences.fontSize.rounded())
        let lineHeight = String(format: "%.2f", (preferences.fontSize + preferences.lineSpacing * 1.35) / max(12, preferences.fontSize))
        let letterSpacing = preferences.letterSpacing != 0 ? "letter-spacing:\(preferences.letterSpacing)px;" : ""
        let textAlign = preferences.justified ? "text-align:justify;" : ""
        let paragraphMargin = Int(preferences.paragraphSpacing.rounded())
        let textIndent = preferences.indent ? "2em" : "0"
        // 左右分页：CSS 多栏，每栏恰好一屏宽、栏间距为 0，栏距 = 100vw，横向滚动即翻页。
        // 多栏会把栏宽撑满容器，若再加栏间距，每页就比屏宽多出间距，越往后翻错位越大；
        // 书籍自带 CSS（含合并到 body 上的 class）也可能改 body/容器的边距与宽度，故用 !important 锁定分页骨架。
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: tingye-resource:; style-src 'unsafe-inline'; font-src data: tingye-resource:; script-src 'none'; connect-src 'none'; frame-src 'none'; base-uri 'none'; form-action 'none'"><style>html,body{height:100%!important;width:auto!important;max-width:none!important;margin:0!important;padding:0!important;border:0!important;columns:auto!important}body{color:\(color);background:\(background);font:\(fontSize)px/\(lineHeight) \(fontFamily);\(letterSpacing)\(textAlign)overflow-wrap:break-word}img,svg,table,video{max-width:100%;height:auto}pre{white-space:pre-wrap}table{border-collapse:collapse}td,th{padding:6px}a{color:\(accent);text-decoration-thickness:1px;text-underline-offset:3px}::selection{background:\(accent);color:\(background == "transparent" ? paper : background)}a.restored-source-link{display:none}mark{background:transparent} \(styles) #ty-reader-book{box-sizing:border-box!important;width:100vw!important;max-width:none!important;height:100%!important;margin:0!important;padding:20px 0!important;border:0!important;column-width:100vw!important;column-count:auto!important;column-gap:0!important;column-fill:auto!important;font:\(fontSize)px/\(lineHeight) \(fontFamily)!important;\(letterSpacing)\(textAlign)} #ty-reader-book p{margin-top:0!important;margin-bottom:\(paragraphMargin)px!important;text-indent:\(textIndent)!important;line-height:\(lineHeight)!important} #ty-reader-book *{overflow:visible!important;columns:auto!important} #ty-reader-book img,#ty-reader-book svg,#ty-reader-book video{height:auto!important;max-width:100%!important;max-height:calc(100vh - 48px)!important;object-fit:contain} #ty-reader-book figure{break-inside:avoid} #ty-reader-book figure img{display:block;margin-left:auto;margin-right:auto} #ty-reader-book pre,#ty-reader-book pre *,#ty-reader-book code{white-space:pre-wrap!important;overflow-wrap:anywhere!important}</style></head><body><article id="ty-reader-book" data-ty-paper="\(paper)" data-ty-fg="\(color)">\(html)</article></body></html>
        """
    }
}
extension UIColor {
    var cssHex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int((min(max(r, 0), 1) * 255).rounded()), Int((min(max(g, 0), 1) * 255).rounded()), Int((min(max(b, 0), 1) * 255).rounded()))
    }
}
