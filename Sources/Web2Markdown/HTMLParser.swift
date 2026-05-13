import SwiftSoup
import Foundation

// MARK: - HTML到Markdown核心转换器

/// 遍历清洗后的HTML DOM树，逐元素生成Markdown文本
/// 支持的HTML元素：h1-h6、p、a、img、ul/ol/li、blockquote、pre/code、strong/b、em/i、br、table
enum HTMLParser {

    // MARK: - 公共方法

    /// 将HTML元素子树转换为Markdown字符串
    /// - Parameters:
    ///   - element: 要转换的HTML起始元素（通常是正文容器）
    ///   - options: 转换配置选项
    /// - Returns: 生成的Markdown格式字符串
    static func convert(element: Element, options: ConversionOptions) throws -> String {
        var markdown = ""
        // 按深度优先遍历子节点，逐个转换为Markdown
        for child in element.children() {
            let block = try convertElement(child, options: options)
            if !block.isEmpty {
                // 块级元素之间加空行分隔
                if !markdown.isEmpty {
                    markdown += "\n\n"
                }
                markdown += block
            }
        }
        return markdown
    }

    // MARK: - 元素分发

    /// 根据元素标签名分发到对应的转换方法
    private static func convertElement(_ element: Element, options: ConversionOptions) throws -> String {
        let tag = element.tagNameNormal()
        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            return try convertHeading(element, options: options)
        case "p":
            return try convertParagraph(element, options: options)
        case "ul":
            return try convertUnorderedList(element, options: options)
        case "ol":
            return try convertOrderedList(element, options: options)
        case "blockquote":
            return try convertBlockquote(element, options: options)
        case "pre":
            return try convertPreformatted(element, options: options)
        case "table":
            return try TableConverter.convert(table: element)
        case "hr":
            return "---"
        case "br":
            return "\n"
        case "a":
            return try convertLink(element, options: options)
        case "img":
            return try convertImage(element, options: options)
        case "strong", "b":
            return "**\(try convertInlineText(element, options: options))**"
        case "em", "i":
            return "*\(try convertInlineText(element, options: options))*"
        case "code":
            return "`\(try element.text())`"
        case "del", "s", "strike":
            return "~~\(try convertInlineText(element, options: options))~~"
        case "sup":
            return "<sup>\(try convertInlineText(element, options: options))</sup>"
        case "sub":
            return "<sub>\(try convertInlineText(element, options: options))</sub>"
        // 块级容器——递归处理子元素，子元素间用空行分隔
        case "div", "section", "article", "main", "aside", "figure", "details", "summary", "fieldset", "turbo-frame", "svg":
            return try convert(element: element, options: options)
        // 内联容器——只提取文本，不改变块结构
        case "span", "label", "small", "mark", "time", "abbr", "cite", "dfn", "kbd", "samp", "var", "q", "u", "ins", "bdi", "bdo", "wbr", "g":
            return try convertInlineText(element, options: options)
        // 完全未知元素——保守处理为内联文本
        default:
            return try convertInlineText(element, options: options)
        }
    }

    // MARK: - 标题转换

    /// 转换h1-h6标题为Markdown atx标题
    private static func convertHeading(_ element: Element, options: ConversionOptions) throws -> String {
        // 从标签名提取标题级别数字（h1 → 1, h2 → 2 ...）
        let tag = element.tagNameNormal()
        guard let levelChar = tag.last, let level = Int(String(levelChar)), (1...6).contains(level) else {
            return try convertInlineText(element, options: options)
        }
        // 生成 # 号前缀（h1=#, h2=## ...）
        let prefix = String(repeating: "#", count: level)
        let text = try convertInlineText(element, options: options)
        return "\(prefix) \(text)"
    }

    // MARK: - 段落转换

    /// 转换p标签——处理内联子元素（文本、链接、加粗、斜体、图片等）
    private static func convertParagraph(_ element: Element, options: ConversionOptions) throws -> String {
        return try convertInlineText(element, options: options)
    }

    // MARK: - 内联文本递归处理

    /// 递归处理元素的内联子节点，生成内联Markdown
    private static func convertInlineText(_ element: Element, options: ConversionOptions) throws -> String {
        var result = ""
        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                // 文本节点——直接输出文本，压缩多余空白
                let text = textNode.text()
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: "")
                // 去除连续空格但保留单空格
                let trimmed = text.unicodeScalars.reduce("") { partial, scalar in
                    if scalar == " " && partial.hasSuffix(" ") { return partial }
                    return partial + String(scalar)
                }
                result += trimmed
            } else if let childElement = node as? Element {
                let tag = childElement.tagNameNormal()
                switch tag {
                case "a":
                    result += try convertLink(childElement, options: options)
                case "img":
                    result += try convertImage(childElement, options: options)
                case "strong", "b":
                    let inner = try convertInlineText(childElement, options: options)
                    result += "**\(inner)**"
                case "em", "i":
                    let inner = try convertInlineText(childElement, options: options)
                    result += "*\(inner)*"
                case "code":
                    // 内联代码使用反引号包裹
                    let code = try childElement.text()
                    result += "`\(code)`"
                case "br":
                    result += "\n"
                case "del", "s", "strike":
                    let inner = try convertInlineText(childElement, options: options)
                    result += "~~\(inner)~~"
                case "sup":
                    let inner = try convertInlineText(childElement, options: options)
                    result += "<sup>\(inner)</sup>"
                case "sub":
                    let inner = try convertInlineText(childElement, options: options)
                    result += "<sub>\(inner)</sub>"
                default:
                    // SVG子元素（text/tspan/title/desc/g）——提取文本内容
                    if tag == "text" || tag == "tspan" || tag == "title" || tag == "desc" || tag == "g" {
                        result += try convertInlineText(childElement, options: options)
                    } else {
                        // 其他内联元素只取文本内容
                        result += try convertInlineText(childElement, options: options)
                    }
                }
            }
        }
        // 压缩最终结果的空白
        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - 链接转换

    /// 转换a标签为Markdown链接语法 [text](url)
    private static func convertLink(_ element: Element, options: ConversionOptions) throws -> String {
        let text = try convertInlineText(element, options: options)
        // 获取href属性并解析为绝对URL
        let href = try element.attr("href")
        guard !href.isEmpty else { return text }
        // 将相对路径转为绝对URL
        let absoluteURL = resolveURL(href, baseURL: options.baseURL)
        return "[\(text)](\(absoluteURL))"
    }

    // MARK: - 图片转换

    /// 转换img标签——配置决定保留图片还是跳过
    private static func convertImage(_ element: Element, options: ConversionOptions) throws -> String {
        // 如果配置不保留图片，返回空字符串
        guard options.keepImages else { return "" }
        let alt = try element.attr("alt")
        let src = try element.attr("src")
        guard !src.isEmpty else { return "" }
        // 将src转为绝对URL
        let absoluteSrc = resolveURL(src, baseURL: options.baseURL)
        return "![\(alt)](\(absoluteSrc))"
    }

    // MARK: - 无序列表转换

    /// 转换ul -> Markdown无序列表（使用 - 前缀）
    private static func convertUnorderedList(_ element: Element, options: ConversionOptions) throws -> String {
        var items: [String] = []
        for li in try element.select("li") {
            let text = try convertInlineText(li, options: options)
            if !text.isEmpty {
                items.append("- \(text)")
            }
        }
        return items.joined(separator: "\n")
    }

    // MARK: - 有序列表转换

    /// 转换ol -> Markdown有序列表（自增编号）
    private static func convertOrderedList(_ element: Element, options: ConversionOptions) throws -> String {
        var items: [String] = []
        for (index, li) in try element.select("li").enumerated() {
            let text = try convertInlineText(li, options: options)
            if !text.isEmpty {
                items.append("\(index + 1). \(text)")
            }
        }
        return items.joined(separator: "\n")
    }

    // MARK: - 引用块转换

    /// 转换blockquote -> Markdown引用块（ > 前缀）
    private static func convertBlockquote(_ element: Element, options: ConversionOptions) throws -> String {
        let content = try convert(element: element, options: options)
        // 为每一行添加 > 前缀
        return content.components(separatedBy: "\n")
            .map { "> \($0)" }
            .joined(separator: "\n")
    }

    // MARK: - 代码块转换

    /// 转换pre/code -> Markdown受防护代码块（```）
    private static func convertPreformatted(_ element: Element, options: ConversionOptions) throws -> String {
        var language = ""
        let codeText: String
        if let codeElement = try element.select("code").first() {
            let className = try codeElement.className()
            if className.hasPrefix("language-") {
                let lang = String(className.dropFirst("language-".count))
                if !lang.isEmpty { language = lang }
            }
            // Prism/Docusaurus 等用 <br> 分隔行；普通 <pre><code> 没有 <br>
            // 前者需递归提取保留换行，后者 .text() 即可
            let hasBr = !(try codeElement.select("br").isEmpty())
            codeText = hasBr ? extractCodeText(from: codeElement) : (try codeElement.text())
        } else {
            let hasBr = !(try element.select("br").isEmpty())
            codeText = hasBr ? extractCodeText(from: element) : (try element.text())
        }
        return "```\(language)\n\(codeText)\n```"
    }

    /// 从代码块元素递归提取文本，<br> 转为换行符
    private static func extractCodeText(from element: Element) -> String {
        var result = ""
        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                result += textNode.text()
            } else if let child = node as? Element {
                let tag = child.tagNameNormal()
                if tag == "br" {
                    result += "\n"
                } else if tag == "span" || tag == "div" {
                    result += extractCodeText(from: child)
                } else {
                    // 其他标签提取文本内容
                    result += extractCodeText(from: child)
                }
            }
        }
        return result
    }

    // MARK: - URL解析辅助

    /// 将相对URL转为绝对URL——基于页面基础URL解析
    private static func resolveURL(_ urlString: String, baseURL: URL) -> String {
        // 已经是绝对URL（以http/https开头）则直接返回
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            return urlString
        }
        // 相对路径使用Foundation的URL解析
        if let resolved = URL(string: urlString, relativeTo: baseURL) {
            return resolved.absoluteString
        }
        return urlString
    }
}
