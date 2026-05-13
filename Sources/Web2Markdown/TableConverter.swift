import SwiftSoup

// MARK: - 表格转换器：HTML <table> 转换为 GFM Markdown 表格

/// 将HTML表格元素转换为GFM（GitHub Flavored Markdown）表格格式
enum TableConverter {

    // MARK: - 公共方法

    /// 将SwiftSoup的table元素转换为Markdown表格字符串
    /// - Parameter tableElement: HTML中的<table>元素
    /// - Returns: GFM格式的Markdown表格字符串
    static func convert(table tableElement: Element) throws -> String {
        // 收集表格中的所有行（包括thead和tbody中的行）
        var rows: [[String]] = []

        // 先处理thead中的行——表头行
        if let thead = try tableElement.select("thead").first() {
            collectRows(from: thead, into: &rows)
        }
        // 再处理tbody中的行——数据行
        if let tbody = try tableElement.select("tbody").first() {
            collectRows(from: tbody, into: &rows)
        }
        // 如果没有thead/tbody，直接处理tr——兼容不规范HTML
        if rows.isEmpty {
            collectRows(from: tableElement, into: &rows)
        }

        // 无有效行时返回空字符串
        guard !rows.isEmpty else { return "" }

        // 计算每列的最大宽度——用于对齐美化，最小3个字符
        var colWidths = [Int](repeating: 3, count: rows[0].count)
        for row in rows {
            for (colIndex, cell) in row.enumerated() {
                // 中文字符宽度约等于2个英文字符，计算显示宽度
                let displayWidth = cell.unicodeScalars.reduce(0) { sum, scalar in
                    sum + (isWideCharacter(scalar) ? 2 : 1)
                }
                if colIndex < colWidths.count {
                    colWidths[colIndex] = max(colWidths[colIndex], displayWidth)
                }
            }
        }

        // 构建Markdown表格
        var result = ""

        // 第一行：表头
        result += "| "
        for (colIndex, cell) in rows[0].enumerated() {
            // 左侧填充空格使列对齐
            let padding = colWidths[colIndex] - cell.unicodeScalars.reduce(0) { $0 + (isWideCharacter($1) ? 2 : 1) }
            result += cell + String(repeating: " ", count: max(0, padding)) + " | "
        }
        result += "\n"

        // 第二行：分隔线（GFM表头分隔行）
        result += "|"
        for width in colWidths {
            // 分隔线宽度对齐列宽
            result += " " + String(repeating: "-", count: width) + " |"
        }
        result += "\n"

        // 剩余行：数据行
        for rowIndex in 1..<rows.count {
            let row = rows[rowIndex]
            result += "| "
            for (colIndex, cell) in row.enumerated() {
                let padding = colWidths[colIndex] - cell.unicodeScalars.reduce(0) { $0 + (isWideCharacter($1) ? 2 : 1) }
                result += cell + String(repeating: " ", count: max(0, padding)) + " | "
            }
            result += "\n"
        }

        return result
    }

    // MARK: - 辅助方法

    /// 从容器元素中收集行数据（处理thead/tbody中的tr）
    private static func collectRows(from container: Element, into rows: inout [[String]]) {
        do {
            let trElements = try container.select("tr")
            for tr in trElements {
                var cells: [String] = []
                // 同时收集th和td——兼容不规范HTML
                let allCells = try tr.select("th, td")
                for cell in allCells {
                    // 获取单元格的纯文本内容，去除首尾空白
                    let text = try cell.text().trimmingCharacters(in: .whitespacesAndNewlines)
                    // 空单元格填入空格以保持表格结构
                    cells.append(text.isEmpty ? " " : text)
                }
                if !cells.isEmpty {
                    rows.append(cells)
                }
            }
        } catch {
            // 收集过程中出错则静默跳过，不影响其他行
        }
    }

    /// 判断字符是否为宽字符（中日韩文字等全角字符）
    private static func isWideCharacter(_ scalar: UnicodeScalar) -> Bool {
        // CJK统一表意文字、平假名、片假名、韩文等全角字符范围
        switch scalar.value {
        case 0x1100...0x115F,   // 韩文辅音
             0x2E80...0xA4CF,   // CJK偏旁部首及统一表意文字
             0xAC00...0xD7A3,   // 韩文音节
             0xF900...0xFAFF,   // CJK兼容表意文字
             0xFE10...0xFE19,   // 竖排标点
             0xFE30...0xFE6F,   // CJK兼容形式
             0xFF00...0xFF60,   // 全角ASCII
             0xFFE0...0xFFE6,   // 全角符号
             0x20000...0x2FFFD, // CJK扩展B+
             0x30000...0x3FFFD: // CJK扩展G+
            return true
        default:
            return false
        }
    }
}
