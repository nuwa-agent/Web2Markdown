import Foundation
import SwiftSoup

// MARK: - HTML清洗器：移除无意义元素，提取正文内容

/// 清洗HTML文档，移除脚本、样式、广告、导航等非正文元素
enum HTMLCleaner {

    // MARK: 需要移除的标签列表——这些标签内容与正文无关

    /// 需要完整移除的标签（包括标签本身和内容）
    private static let removeTags: Set<String> = [
        "script", "style", "noscript", "iframe", "object", "embed", "applet",
        "canvas", "video", "audio", "source", "template",
    ]

    /// 广告相关CSS选择器模式——通过类名或ID匹配广告元素
    private static let adSelectors: [String] = [
        "[class*='ad-']", "[class*='ad_']", "[class*='ads-']", "[class*='ads_']",
        "[class*='advertisement']", "[class*='sponsor']", "[class*='promo']",
        "[class*='banner']",
        "[id*='ad-']", "[id*='ad_']", "[id*='ads-']", "[id*='ads_']",
        "[id*='advertisement']", "[id*='sponsor']",
        "[class*='social-share']", "[class*='share-']",
        "[class*='comment']", "[class*='comments']",
        "aside", ".sidebar", ".widget",
        "ins.adsbygoogle",
    ]

    /// 导航/头部/尾部相关选择器——在正文提取时避免这些区域
    private static let structuralSelectors: [String] = [
        "header", "footer", "nav", ".nav", ".navigation",
        "#header", "#footer", "#nav", "#navigation",
        "[role='navigation']", "[role='banner']", "[role='contentinfo']",
        ".header", ".footer", ".navbar", ".menu",
    ]

    // MARK: - 公共方法

    /// 清洗HTML文档，返回清洗后的Document对象
    /// - Parameter html: 原始HTML字符串
    /// - Returns: 清洗后的SwiftSoup Document，只包含正文内容
    static func clean(html: String) throws -> Document {
        // 前置步骤：在 SwiftSoup 解析前预处理 Rouge 代码块
        // SwiftSoup 会折叠 <pre> 内的换行符，因此在解析前用正则展开
        let preprocessed = preprocessRougeBlocks(html)
        
        // 使用SwiftSoup解析HTML字符串
        let doc = try SwiftSoup.parse(preprocessed)

        // 第一步：移除无用标签（script/style/video等）
        for tag in removeTags {
            try doc.select(tag).remove()
        }

        // 第二步：移除广告元素
        for selector in adSelectors {
            try doc.select(selector).remove()
        }

        // 第三步：移除结构元素（header/footer/nav等导航区域）
        for selector in structuralSelectors {
            try doc.select(selector).remove()
        }

        // 第三步半：剥离代码高亮的行号栏（Rouge/Highlight.js 等语法高亮器的行号标记）
        // 这些元素（.rouge-gutter, .lineno, .gutter）包含的数字行号不应混入最终Markdown代码块
        let codeGutterSelectors = [".rouge-gutter", ".lineno", ".gutter", ".line-numbers"]
        for selector in codeGutterSelectors {
            try doc.select(selector).remove()
        }

        // 第3.75步：展平 Docusaurus OpenAPI schema 块 → fenced 文本块
        // 这些深层嵌套的 <details>/<li>/<div> 转换为 Markdown 后会丢失层级
        flattenOpenAPISchemas(in: doc)

        // 第四步：移除空元素——没有文本内容的div/span/p等
        try removeEmptyElements(doc)

        return doc
    }

    // MARK: - 辅助方法

    /// 在 SwiftSoup 解析前预处理 Rouge 代码块：unwrap table → 简单 <pre>
    /// SwiftSoup 会折叠 <pre> 内的换行符，导致丧失代码行的换行。在预处理阶段
    /// 用正则将整个 Rouge 嵌套结构替换为单独的 <pre> 块
    private static func preprocessRougeBlocks(_ html: String) -> String {
        // 匹配 .highlighter-rouge 包裹的完整代码块，提取 .rouge-code 中的 pre 内容
        guard let regex = try? NSRegularExpression(
            pattern: #"<div class="highlighter-rouge">[\s\S]*?<td class="rouge-code">[\s\S]*?<pre>([\s\S]*?)</pre>[\s\S]*?</div>\s*</div>\s*</div>"#,
            options: []
        ) else { return html }

        return regex.stringByReplacingMatches(
            in: html,
            range: NSRange(html.startIndex..., in: html),
            withTemplate: #"<pre>$1</pre>"#
        )
    }

    /// 展开 Docusaurus OpenAPI schema 嵌套结构为 fenced 文本块
    /// 提取每个 <li class="openapi-schema__list-item"> 字段的文本并换行拼接
    private static func flattenOpenAPISchemas(in doc: Document) {
        do {
            let containers = try doc.select(".openapi-tabs__schema-container, .openapi-tabs__response-container")
            for container in containers {
                var lines: [String] = []
                try collectSchemaLines(from: container, indent: 0, into: &lines)
                let trimmed = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let escaped = trimmed
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: ">", with: "&gt;")
                let raw = "<pre>\(escaped)</pre>"
                if let newBlock = try? SwiftSoup.parseBodyFragment(raw).select("pre").first() {
                    try container.replaceWith(newBlock)
                }
            }
        } catch {}
    }

    /// 将 OpenAPI schema 子树逐行收集到 lines 数组中
    private static func collectSchemaLines(from element: Element, indent: Int, into lines: inout [String]) throws {
        let pad = String(repeating: "  ", count: indent)

        // details summary 作为标题
        if element.tagNameNormal() == "details" {
            if let summary = try element.select("summary").first() {
                let t = try summary.text().trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append("\(pad)\(t)") }
            }
        }

        // oneOf tabs 提取标签名
        if element.hasClass("openapi-tabs__schema-list-container") {
            let labels = try element.select(".openapi-schema__label, .openapi-tabs__schema-label").map {
                try $0.text().trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !labels.isEmpty {
                lines.append("\(pad)oneOf [\(labels.joined(separator: " | "))]")
            }
        }

        for child in element.children() {
            let el = child
            let tag = el.tagNameNormal()
            if el.hasAttr("hidden") { continue }

            let cls = try el.className()

            // 核心：schema 列表项 → 一行
            if cls.contains("openapi-schema__list-item") {
                let name = try el.select(".openapi-schema__property").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let type = try el.select(".openapi-schema__name").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let req = try el.select(".openapi-schema__required").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines)
                let nul = try el.select(".openapi-schema__nullable").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines)
                let dep = !(try el.select(".openapi-schema__deprecated").isEmpty())

                var tags = [String]()
                if let r = req { tags.append(r) }
                if let n = nul { tags.append(n) }
                if dep { tags.append("deprecated") }
                let tagsStr = tags.isEmpty ? "" : ", \(tags.joined(separator: "; "))"

                var line = "\(pad)\(name)"
                if !type.isEmpty { line += ": \(type)\(tagsStr)" }
                lines.append(line)

                // 描述 / 可能值
                for p in try el.select("p") {
                    let t = try p.text().trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { lines.append("\(pad)  \(t)") }
                }

                // 内嵌 details / schema 容器（缩进递归）
                for nested in try el.select("details.openapi-markdown__details, .openapi-tabs__schema-container") {
                    try collectSchemaLines(from: nested, indent: indent + 1, into: &lines)
                }
                continue
            }

            // Array [ / ]
            let text = try el.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if text == "Array [" || text == "]" {
                lines.append("\(pad)\(text)")
                continue
            }

            // 递归进入容器元素
            if tag == "div" || tag == "ul" || tag == "li" || tag == "details" || tag == "span" || tag == "strong" || tag == "p" {
                try collectSchemaLines(from: el, indent: indent, into: &lines)
                continue
            }
        }
    }

    /// 递归移除没有实质内容的空元素（保留自闭合标签如img/br/hr）
    private static func removeEmptyElements(_ doc: Document) throws {
        // 持续清理直到没有新移除的元素
        var removed = true
        while removed {
            removed = false
            // 遍历body下的所有元素
            guard let body = doc.body() else { break }
            let allElements = try body.select("*")
            for element in allElements {
                let tagName = element.tagNameNormal()
                // 跳过自闭合标签和保留标签——它们没有文本内容但有展示意义
                let selfClosing = ["img", "br", "hr", "input", "meta", "link", "area", "base", "col", "embed", "source", "track", "wbr"]
                if selfClosing.contains(tagName) { continue }
                // 检查元素是否为空——没有文本也没有子元素
                let hasText = !element.ownText().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let hasChildren = !element.children().isEmpty()
                if !hasText && !hasChildren {
                    try element.remove()
                    removed = true
                }
            }
        }
    }

    /// 定位页面正文容器——优先选择article/main标签，找不到则用body
    /// - Parameter doc: 清洗后的Document
    /// - Returns: 正文容器元素
    static func findContentRoot(in doc: Document) throws -> Element {
        // 优先级：article > main > [role=main] > body
        if let article = try doc.select("article").first() {
            return article
        }
        if let main = try doc.select("main").first() {
            return main
        }
        if let roleMain = try doc.select("[role='main']").first() {
            return roleMain
        }
        // 有body则用body，没有则用Document自身（SwiftSoup的Document也是Element）
        if let body = doc.body() {
            return body
        }
        return doc
    }
}
