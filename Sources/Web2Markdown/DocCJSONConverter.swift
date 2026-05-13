import Foundation

// MARK: - DocC JSON → Markdown 转换器

/// 将 Apple DocC 生成的 JSON 数据转换为 Markdown
///
/// DocC 框架生成的文档页面是纯 CSR（Vue.js SPA），
/// 但服务端同时提供 `/data/documentation/.../page.json` 端点，
/// 包含结构化的文档内容（段落、标题、代码块、列表等）。
enum DocCJSONConverter {

    // MARK: - 主入口

    /// 从 DocC JSON 字符串转换为 Markdown
    static func convert(jsonString: String) throws -> String {
        guard let data = jsonString.data(using: .utf8) else {
            throw ConversionError.conversionFailed("无法编码JSON数据")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let root = json else {
            throw ConversionError.conversionFailed("JSON根对象格式错误")
        }
        return try convertRoot(root)
    }

    // MARK: - 根文档处理

    private static func convertRoot(_ root: [String: Any]) throws -> String {
        var markdown = ""

        // 文档标题
        if let metadata = root["metadata"] as? [String: Any],
           let title = metadata["title"] as? String {
            markdown += "# \(title)\n\n"
        }

        // 摘要
        if let abstracts = root["abstract"] as? [[String: Any]] {
            for abstract in abstracts {
                if let text = abstract["text"] as? String {
                    markdown += "> \(text)\n\n"
                }
            }
        }

        // 主要内容区块
        if let sections = root["primaryContentSections"] as? [[String: Any]] {
            for section in sections {
                let content = try convertSection(section)
                if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    markdown += content + "\n\n"
                }
            }
        }

        return markdown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 内容区块分发

    private static func convertSection(_ section: [String: Any]) throws -> String {
        guard let content = section["content"] as? [[String: Any]] else {
            return ""
        }
        var result = ""
        for item in content {
            let block = try convertContentItem(item)
            if !block.isEmpty {
                if !result.isEmpty { result += "\n\n" }
                result += block
            }
        }
        return result
    }

    // MARK: - 内容项分发

    private static func convertContentItem(_ item: [String: Any]) throws -> String {
        guard let type = item["type"] as? String else { return "" }

        switch type {
        case "heading":
            let level = item["level"] as? Int ?? 1
            let text = try convertInlineContent(item["inlineContent"] as? [[String: Any]] ?? [])
            return "\(String(repeating: "#", count: level)) \(text)"
        case "paragraph":
            return try convertInlineContent(item["inlineContent"] as? [[String: Any]] ?? [])
        case "codeListing":
            return try convertCodeListing(item)
        case "unorderedList":
            return try convertList(item, prefix: "- ")
        case "orderedList":
            return try convertList(item, prefix: nil)
        case "aside":
            return try convertAside(item)
        case "termList":
            return try convertTermList(item)
        case "table":
            return try convertTable(item)
        case "step":
            return try convertStep(item)
        default:
            // 未知类型回退到内联文本提取
            return try convertInlineContent(item["inlineContent"] as? [[String: Any]] ?? [])
        }
    }

    // MARK: - 内联内容处理

    /// 将 inlineContent 数组转换为 Markdown 内联文本
    private static func convertInlineContent(_ inline: [[String: Any]]) throws -> String {
        var result = ""
        for token in inline {
            guard let tokenType = token["type"] as? String else { continue }
            switch tokenType {
            case "text":
                result += token["text"] as? String ?? ""
            case "codeVoice":
                result += "`\(token["code"] as? String ?? "")`"
            case "strong":
                let inner = try convertInlineContent(token["inlineContent"] as? [[String: Any]] ?? [])
                result += "**\(inner)**"
            case "emphasis":
                let inner = try convertInlineContent(token["inlineContent"] as? [[String: Any]] ?? [])
                result += "*\(inner)*"
            case "reference":
                result += try convertReference(token)
            case "image":
                result += try convertImageToken(token)
            case "inlineHead":
                result += token["code"] as? String ?? ""
            default:
                // 未知内联类型，尝试取text
                result += token["text"] as? String ?? ""
            }
        }
        return result
    }

    // MARK: - 引用/链接

    private static func convertReference(_ token: [String: Any]) throws -> String {
        let text = try convertInlineContent(token["inlineContent"] as? [[String: Any]] ?? [])
        let identifier = token["identifier"] as? String ?? ""
        let url: String
        // 从references中查找URL，否则用identifier
        // 简化处理：大多数DocC引用identifier本身就是URL路径
        if identifier.hasPrefix("doc://") {
            url = "" // 内部文档引用，没有外部URL
        } else if identifier.hasPrefix("http") {
            url = identifier
        } else {
            url = ""
        }
        if url.isEmpty {
            return text
        }
        return "[\(text)](\(url))"
    }

    // MARK: - 图片

    private static func convertImageToken(_ token: [String: Any]) throws -> String {
        let alt = (token["inlineContent"] as? [[String: Any]])
            .flatMap { try? convertInlineContent($0) } ?? ""
        let identifier = token["identifier"] as? String ?? ""
        return "![\(alt)](\(identifier))"
    }

    // MARK: - 代码块

    private static func convertCodeListing(_ item: [String: Any]) throws -> String {
        let code = item["code"] as? [String] ?? []
        let joined = code.joined(separator: "\n")
        let language = item["language"] as? String ?? ""
        return "```\(language)\n\(joined)\n```"
    }

    // MARK: - 列表

    private static func convertList(_ item: [String: Any], prefix: String?) throws -> String {
        let items = item["items"] as? [[String: Any]] ?? []
        var result: [String] = []
        for (index, listItem) in items.enumerated() {
            let content = try convertInlineContent(listItem["inlineContent"] as? [[String: Any]] ?? [])
            if !content.isEmpty {
                let marker = prefix ?? "\(index + 1). "
                result.append("\(marker)\(content)")
            }
        }
        return result.joined(separator: "\n")
    }

    // MARK: - 旁白/注释

    private static func convertAside(_ item: [String: Any]) throws -> String {
        let style = item["style"] as? String ?? "note"
        let content = try convertSection(item)
        // 用引用块包装旁白
        let lines = content.components(separatedBy: "\n")
        let prefix = style == "important" || style == "warning" ? "> **\(style.capitalized):** " : "> "
        let mapped = lines.enumerated().map { (i, line) in i == 0 ? "\(prefix)\(line)" : "> \(line)" }
        return mapped.joined(separator: "\n")
    }

    // MARK: - 术语列表

    private static func convertTermList(_ item: [String: Any]) throws -> String {
        let terms = item["terms"] as? [[String: Any]] ?? []
        var result: [String] = []
        for term in terms {
            let t = try convertInlineContent(term["inlineContent"] as? [[String: Any]] ?? [])
            let d = try convertSection(term)
            if !t.isEmpty {
                result.append("**\(t)** — \(d)")
            }
        }
        return result.joined(separator: "\n\n")
    }

    // MARK: - 表格

    private static func convertTable(_ item: [String: Any]) throws -> String {
        let rows = item["rows"] as? [[String: Any]] ?? []
        guard let header = item["header"] as? [String: Any],
              let headerCells = header["cells"] as? [[String: Any]] else {
            return ""
        }
        // 构建表头
        let colCount = headerCells.count
        guard colCount > 0 else { return "" }
        var allRows: [[String]] = []
        let headerRow = try headerCells.map { try convertInlineContent($0["inlineContent"] as? [[String: Any]] ?? []) }
        allRows.append(headerRow)
        for row in rows {
            if let cells = row["cells"] as? [[String: Any]] {
                let rowContent = try cells.map { try convertInlineContent($0["inlineContent"] as? [[String: Any]] ?? []) }
                allRows.append(rowContent)
            }
        }
        // 计算列宽
        var colWidths = [Int](repeating: 3, count: colCount)
        for row in allRows {
            for (i, cell) in row.enumerated() where i < colCount {
                colWidths[i] = max(colWidths[i], cell.count)
            }
        }
        // 输出
        var result = ""
        // 表头行
        result += "|"
        for (i, cell) in allRows[0].enumerated() {
            result += " \(cell.padding(toLength: colWidths[i], withPad: " ", startingAt: 0)) |"
        }
        result += "\n"
        // 分隔行
        result += "|"
        for w in colWidths {
            result += " \(String(repeating: "-", count: w)) |"
        }
        result += "\n"
        // 数据行
        for rowIndex in 1..<allRows.count {
            let row = allRows[rowIndex]
            result += "|"
            for (i, cell) in row.enumerated() {
                result += " \(cell.padding(toLength: colWidths[i], withPad: " ", startingAt: 0)) |"
            }
            result += "\n"
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 步骤

    private static func convertStep(_ item: [String: Any]) throws -> String {
        let caption = (item["caption"] as? [[String: Any]])
            .flatMap { try? convertInlineContent($0) } ?? ""
        let code = item["code"] as? [String] ?? []
        let language = item["language"] as? String ?? ""
        var result = ""
        if !caption.isEmpty {
            result += "**\(caption)**\n\n"
        }
        if !code.isEmpty {
            result += "```\(language)\n\(code.joined(separator: "\n"))\n```"
        }
        return result
    }
}
