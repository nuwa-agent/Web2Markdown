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
        // 使用SwiftSoup解析HTML字符串
        let doc = try SwiftSoup.parse(html)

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

        // 将 Rouge 语法高亮的 <div class="highlighter-rouge"><div class="highlight"><code><table>...
        // 这样的深层嵌套展开为简单的 <pre> 块，让HTMLParser直接识别为代码块
        // 结构：.highlighter-rouge > .highlight > code > table.rouge-table > tbody > tr > td.rouge-code > pre
        let rougeDivs = try doc.select(".highlighter-rouge")
        for rougeDiv in rougeDivs {
            guard let codePre = try rougeDiv.select(".rouge-code pre").first() else { continue }
            // 提取代码文本（去掉<span>语法高亮标签但保留结构）
            let codeText = codePre.textNodes()
                .map { $0.text() }
                .joined()
            let cleanCode = codePre.ownText().isEmpty ? (try codePre.text()) : codeText
            // 创建简单 <pre> 替换整个 Rouge 块
            let raw = "<pre>\(SwiftSoup.Entities.escape(cleanCode))</pre>"
            let newPre = try SwiftSoup.parseBodyFragment(raw).select("pre").first()!
            try rougeDiv.replaceWith(newPre)
        }

        // 第四步：移除空元素——没有文本内容的div/span/p等
        try removeEmptyElements(doc)

        return doc
    }

    // MARK: - 辅助方法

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
