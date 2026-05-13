import Foundation
import SwiftSoup
import Markdown

// MARK: - 类型别名（解决SwiftSoup.Document与Markdown.Document的歧义）

/// SwiftSoup的HTML文档类型
private typealias HTMLDocument = SwiftSoup.Document

// MARK: - Web2Markdown 库对外入口

/// Web2Markdown：将网页URL的HTML内容转换为Markdown格式文档
///
/// 使用方式：
/// ```swift
/// let converter = Web2Markdown()
/// let result = try await converter.convert(url: URL(string: "https://example.com")!)
/// print(result.markdown)
/// ```
public struct Web2Markdown {

    // MARK: 初始化

    /// 创建转换器实例
    public init() {}

    // MARK: - 转换流程编排

    /// 主转换方法：从URL下载HTML，清洗，转换主体内容为Markdown，
    /// 提取并下载异步内容，最后合并输出
    /// - Parameters:
    ///   - url: 要转换的页面URL
    ///   - options: 转换配置（可选，使用默认配置则传nil）
    /// - Returns: ConversionResult包含Markdown、标题、资源信息等
    public func convert(url: URL, options: ConversionOptions? = nil) async throws -> ConversionResult {
        var warnings: [String] = []
        var debugLog = ""

        let opts = options ?? ConversionOptions(baseURL: url)
        let useDebug = opts.debug

        let startTime = Date()
        if useDebug { debugLog += "🔍 Web2Markdown 调试模式\n"; debugLog += "══════════════════════════════\n" }

        // 第一步：下载HTML页面内容
        if useDebug { debugLog += "📥 [1/8] 下载 HTML 页面...\n" }
        let downloadStart = Date()
        let (html, finalURL, _) = try await HTMLDownloader.download(url: url)
        if useDebug {
            let htmlKB = Double(html.utf8.count) / 1024.0
            debugLog += "   原始URL: \(url.absoluteString)\n"
            debugLog += "   最终URL: \(finalURL.absoluteString)\n"
            debugLog += "   HTML大小: \(String(format: "%.1f", htmlKB)) KB\n"
            debugLog += "   下载耗时: \(String(format: "%.2f", Date().timeIntervalSince(downloadStart)))s\n"
        }

        // 第六步（前置）：提取异步内容URL——必须在清洗前用原始HTML提取script标签
        var asyncResources: [AsyncResource] = []
        if useDebug { debugLog += "🔌 [6/8] JXKit 执行 JS 提取异步 URL（在清洗前用原始HTML）...\n" }
        let asyncStart = Date()
        if opts.includeAsyncContent {
            do {
                // 用原始HTML解析临时Document提取异步URL（清洗会删除script标签）
                let rawDoc = try SwiftSoup.parse(html)
                asyncResources = try await AsyncContentExtractor.extractAsyncResources(from: rawDoc, pageURL: finalURL)
            } catch {
                warnings.append("异步内容提取失败: \(error.localizedDescription)")
                if useDebug { debugLog += "   ⚠️ 提取失败: \(error.localizedDescription)\n" }
            }
        }
        if useDebug {
            let textCount = asyncResources.filter { $0.kind == .possibleText || $0.kind == .unknown }.count
            let mediaCount = asyncResources.filter { $0.kind == .media }.count
            debugLog += "   提取到 \(asyncResources.count) 个异步资源 (文本候选: \(textCount), 媒体: \(mediaCount))\n"
            if useDebug && asyncResources.count > 0 {
                for res in asyncResources {
                    debugLog += "     - [\(res.source)] \(res.url.absoluteString)\n"
                }
            }
            debugLog += "   异步提取耗时: \(String(format: "%.2f", Date().timeIntervalSince(asyncStart)))s\n"
        }

        // 第二步：清洗HTML（移除脚本、广告、导航等）——获取干净的正文文档
        if useDebug { debugLog += "🧹 [2/8] 清洗 HTML（去脚本/样式/广告/导航）...\n" }
        let cleanStart = Date()
        let cleanedDoc: HTMLDocument
        do {
            cleanedDoc = try HTMLCleaner.clean(html: html)
        } catch {
            throw ConversionError.parseError("HTML清洗失败: \(error.localizedDescription)")
        }
        if useDebug {
            let cleanedHTML = try cleanedDoc.html()
            let cleanedKB = Double(cleanedHTML.utf8.count) / 1024.0
            debugLog += "   清洗后HTML大小: \(String(format: "%.1f", cleanedKB)) KB\n"
            debugLog += "   压缩率: \(String(format: "%.1f", (1.0 - cleanedKB / max(Double(html.utf8.count) / 1024.0, 0.001)) * 100))%\n"
            debugLog += "   清洗耗时: \(String(format: "%.2f", Date().timeIntervalSince(cleanStart)))s\n"
        }

        // 第三步：提取页面标题和描述
        let title = extractTitle(from: cleanedDoc) ?? finalURL.absoluteString
        let description = extractMetaDescription(from: cleanedDoc)
        if useDebug { debugLog += "📝 [3/8] 提取标题: \(title)\n" }
        if let desc = description, useDebug {
            debugLog += "   描述: \(desc.prefix(80))...\n"
        }

        // 第四步：定位正文容器并转换为Markdown
        if useDebug { debugLog += "🔄 [4/8] DOM 遍历转换为 Markdown...\n" }
        let convertStart = Date()
        let contentRoot = try HTMLCleaner.findContentRoot(in: cleanedDoc)
        let rawMarkdown = try HTMLParser.convert(element: contentRoot, options: opts)
        if useDebug {
            let rawKB = Double(rawMarkdown.utf8.count) / 1024.0
            let lineCount = rawMarkdown.components(separatedBy: "\n").count
            debugLog += "   正文容器标签: <\(contentRoot.tagNameNormal())>\n"
            debugLog += "   原始Markdown大小: \(String(format: "%.1f", rawKB)) KB, \(lineCount) 行\n"
            debugLog += "   转换耗时: \(String(format: "%.2f", Date().timeIntervalSince(convertStart)))s\n"
        }

        // 第五步：使用swift-markdown的AST验证和规范化Markdown
        if useDebug { debugLog += "✅ [5/8] swift-markdown AST 验证...\n" }
        let astStart = Date()
        let normalizedMarkdown = try normalizeMarkdown(rawMarkdown, debug: useDebug, debugLog: &debugLog)
        if useDebug {
            let normKB = Double(normalizedMarkdown.utf8.count) / 1024.0
            let lineCount = normalizedMarkdown.components(separatedBy: "\n").count
            debugLog += "   规范化后大小: \(String(format: "%.1f", normKB)) KB, \(lineCount) 行\n"
            debugLog += "   AST耗时: \(String(format: "%.2f", Date().timeIntervalSince(astStart)))s\n"
        }

        // 第五步半：正文为空时尝试多重回退
        let trimmedPrimary = normalizedMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let isContentEmpty = trimmedPrimary.isEmpty || trimmedPrimary == title || trimmedPrimary.count < 50
        var primaryMarkdown = normalizedMarkdown
        var remainingResources = asyncResources

        if isContentEmpty {
            // 回退方案1：DocC数据JSON端点（docs.swift.org等基于DocC的站点）
            if useDebug { debugLog += "⚠️  [5.5] 正文为空，尝试 DocC JSON 端点...\n" }
            do {
                if let fallback = try await fetchDocCJSONContent(from: cleanedDoc, pageURL: finalURL, debug: useDebug, debugLog: &debugLog) {
                    primaryMarkdown = fallback
                }
            } catch {
                if useDebug { debugLog += "   ⚠️  DocC JSON回退失败: \(error.localizedDescription)\n" }
            }
        }

        if isContentEmpty && primaryMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).count < 50 {
            // 回退方案2：llms.txt标准（platform.xiaomimimo.com等AI友好站点）
            if useDebug { debugLog += "⚠️  [5.5] 正文为空，尝试 llms.txt 标准...\n" }
            do {
                if let fallback = try await fetchLLMSTXTContent(from: cleanedDoc, pageURL: finalURL, debug: useDebug, debugLog: &debugLog) {
                    primaryMarkdown = fallback
                }
            } catch {
                if useDebug { debugLog += "   ⚠️  llms.txt回退失败: \(error.localizedDescription)\n" }
            }
        }

        if isContentEmpty && primaryMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).count < 50 && !remainingResources.isEmpty {
            // 回退方案3：alternate Markdown链接（developer.apple.com等）
            if useDebug { debugLog += "⚠️  [5.5] 正文为空，尝试回退到 alternate Markdown 链接...\n" }
            do {
                let (fallbackMD, fallbackRemaining) = try await fetchAlternateMarkdown(
                    resources: remainingResources,
                    options: opts,
                    debug: useDebug,
                    debugLog: &debugLog
                )
                if let md = fallbackMD {
                    primaryMarkdown = md
                    remainingResources = fallbackRemaining
                    if useDebug {
                        let kb = Double(md.utf8.count) / 1024.0
                        debugLog += "   ✅ 回退成功，Markdown 大小: \(String(format: "%.1f", kb)) KB\n"
                    }
                }
            } catch {
                if useDebug { debugLog += "   ⚠️  回退失败: \(error.localizedDescription)\n" }
            }
        }

        // 第七步：下载异步文本内容并转换为Markdown，拼接到末尾
        var allMarkdown = primaryMarkdown
        if useDebug { debugLog += "📥 [7/8] 下载异步文本内容并转换...\n" }
        let asyncDownloadStart = Date()
        let asyncMarkdown = try await downloadAndConvertAsyncContent(
            resources: remainingResources,
            options: opts,
            warnings: &warnings,
            debug: useDebug,
            debugLog: &debugLog
        )
        if !asyncMarkdown.isEmpty {
            allMarkdown += "\n\n" + asyncMarkdown
        }
        if useDebug {
            debugLog += "   异步下载耗时: \(String(format: "%.2f", Date().timeIntervalSince(asyncDownloadStart)))s\n"
        }

        // 第八步：构建完整文档元数据头部
        if useDebug { debugLog += "📄 [8/8] 构建最终 Markdown 文档...\n" }
        let fullMarkdown = buildDocument(
            title: title,
            sourceURL: finalURL,
            description: description,
            markdown: allMarkdown,
            asyncResources: asyncResources
        )
        if useDebug {
            let totalKB = Double(fullMarkdown.utf8.count) / 1024.0
            let lineCount = fullMarkdown.components(separatedBy: "\n").count
            let totalTime = Date().timeIntervalSince(startTime)
            debugLog += "   最终文档大小: \(String(format: "%.1f", totalKB)) KB, \(lineCount) 行\n"
            debugLog += "══════════════════════════════\n"
            debugLog += "⏱️  总耗时: \(String(format: "%.2f", totalTime))s\n"
        }

        return ConversionResult(
            markdown: fullMarkdown,
            title: title,
            sourceURL: url,
            finalURL: finalURL,
            asyncResources: asyncResources,
            warnings: warnings,
            debugInfo: debugLog
        )
    }

    // MARK: - 标题提取

    /// 从清洗后的HTMLDocument提取页面标题
    private func extractTitle(from doc: HTMLDocument) -> String? {
        do {
            if let titleTag = try doc.select("title").first() {
                let text = try titleTag.text().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
            if let h1 = try doc.select("h1").first() {
                let text = try h1.text().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        } catch {
        }
        return nil
    }

    /// 提取页面 SEO 描述（og:description > meta description）
    private func extractMetaDescription(from doc: HTMLDocument) -> String? {
        do {
            // 优先 og:description（社交分享描述，通常更精确）
            if let ogDesc = try doc.select("meta[property='og:description']").first() {
                let text = try ogDesc.attr("content").trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
            // 回退到 meta description
            if let metaDesc = try doc.select("meta[name='description']").first() {
                let text = try metaDesc.attr("content").trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        } catch {
        }
        return nil
    }

    // MARK: - Markdown规范化（使用swift-markdown处理AST）

    private func normalizeMarkdown(_ raw: String, debug: Bool, debugLog: inout String) throws -> String {
        let document = Markdown.Document(parsing: raw)
        let formatted = document.format()
        if debug && formatted.isEmpty && !raw.isEmpty {
            debugLog += "   ⚠️  AST格式化返回空结果（可能解析失败），回退到原始输出\n"
            return raw
        }
        return formatted.isEmpty ? raw : formatted
    }

    /// 去除字符串中的HTML注释（<!-- ... -->）
    private func stripHTMLComments(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<!--[\s\S]*?-->"#,
            options: []
        ) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: ""
        )
    }

    // MARK: - 异步内容下载与转换

    /// 尝试从 DocC 数据 JSON 端点获取内容
    /// DocC 生成的文档页面（如 docs.swift.org）是纯 CSR，
    /// 但服务端同时提供 /data/documentation/.../page.json
    private func fetchDocCJSONContent(
        from doc: HTMLDocument,
        pageURL: URL,
        debug: Bool,
        debugLog: inout String
    ) async throws -> String? {
        // DocC JSON端点模式：路径中的 /documentation/ 替换为 /data/documentation/，加 .json 后缀
        let path = pageURL.path
        guard path.contains("/documentation/") else { return nil }

        // 将 /documentation/ 替换为 /data/documentation/
        let dataPath: String
        if let range = path.range(of: "/documentation/") {
            dataPath = path[..<range.lowerBound] + "/data" + path[range.lowerBound...]
        } else {
            return nil
        }

        let baseURL = "\(pageURL.scheme ?? "https")://\(pageURL.host ?? "")"
        // 去掉末尾斜杠后加 .json
        let cleanPath = dataPath.hasSuffix("/") ? String(dataPath.dropLast()) : dataPath
        let urlStr = "\(baseURL)\(cleanPath).json"

        guard let jsonURL = URL(string: urlStr) else { return nil }
        if debug { debugLog += "   🔗 尝试 DocC JSON: \(jsonURL.absoluteString)\n" }

        let jsonContent = try await HTMLDownloader.downloadAsyncContent(url: jsonURL)

        // 用 DocC JSON → Markdown 转换器
        let md = try DocCJSONConverter.convert(jsonString: jsonContent)
        let trimmed = md.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 用 swift-markdown AST 规范化
        return try normalizeMarkdown(trimmed, debug: debug, debugLog: &debugLog)
    }

    /// 通过 llms.txt 标准获取 CSR 页面内容
    /// 站点在 <link rel="llms" href="./llms.txt"> 中暴露AI友好的内容索引
    private func fetchLLMSTXTContent(
        from doc: HTMLDocument,
        pageURL: URL,
        debug: Bool,
        debugLog: inout String
    ) async throws -> String? {
        // 从页面提取 llms.txt 相对链接
        guard let llmsHref = (try? doc.select("link[rel='llms']").first()?.attr("href")),
              !llmsHref.isEmpty else { return nil }

        // 解析为绝对URL
        let llmsURL: URL
        if let resolved = URL(string: llmsHref, relativeTo: pageURL)?.absoluteURL {
            llmsURL = resolved
        } else {
            return nil
        }

        // 如果llms.txt是相对路径(./llms.txt)，SPA路由可能拦截返回HTML壳
        // 优先尝试根目录的llms.txt
        var llmsContent: String?
        let rootLLMS = URL(string: "\(pageURL.scheme ?? "https")://\(pageURL.host ?? "")/llms.txt")!
        let candidates: [URL] = [rootLLMS, llmsURL]
        for candidateURL in candidates {
            guard let content = try? await HTMLDownloader.downloadAsyncContent(url: candidateURL) else { continue }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            // 跳过SPA路由返回的HTML壳（以 <!doctype 或 <html 开头）
            if trimmed.lowercased().hasPrefix("<!doctype") || trimmed.lowercased().hasPrefix("<html") { continue }
            guard !trimmed.isEmpty else { continue }
            llmsContent = content
            if debug { debugLog += "   🔗 获取 llms.txt: \(candidateURL.absoluteString)\n" }
            break
        }
        guard let llmsText = llmsContent else { return nil }

        // llms.txt格式：每行是 [Title](url) 的Markdown链接
        // 找到与当前页面path最匹配的.md链接
        let pageSlug = pageURL.lastPathComponent
        var bestMatch: String?
        for line in llmsText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 匹配 [*](*md) 形式
            guard let rx = try? NSRegularExpression(pattern: #"\[.*?\]\((.*?\.md)\)"#) else { continue }
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            guard let match = rx.firstMatch(in: trimmed, range: range),
                  match.numberOfRanges >= 2,
                  let urlRange = Range(match.range(at: 1), in: trimmed) else { continue }
            let mdURL = String(trimmed[urlRange])
            // 优先匹配包含页面slug的链接
            if mdURL.lowercased().contains(pageSlug.lowercased()) {
                bestMatch = mdURL
                break
            }
            if bestMatch == nil {
                bestMatch = mdURL
            }
        }

        guard let foundMD = bestMatch else { return nil }
        guard let mdURL = URL(string: foundMD) ?? URL(string: foundMD, relativeTo: pageURL) else { return nil }
        let absoluteMDURL = mdURL.scheme?.isEmpty ?? true ? mdURL.absoluteURL : mdURL

        if debug { debugLog += "   📄 通过 llms.txt 获取: \(absoluteMDURL.absoluteString)\n" }

        let content = try await HTMLDownloader.downloadAsyncContent(url: absoluteMDURL)
        let cleaned = stripHTMLComments(content)
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        return try normalizeMarkdown(trimmed, debug: debug, debugLog: &debugLog)
    }

    /// 正文HTML为空时，尝试从asyncResources中查找alternate Markdown链接作为主内容
    /// - Returns: (Markdown正文, 剩余的异步资源列表)
    private func fetchAlternateMarkdown(
        resources: [AsyncResource],
        options: ConversionOptions,
        debug: Bool,
        debugLog: inout String
    ) async throws -> (String?, [AsyncResource]) {
        var remaining = resources
        // 遍历资源，找到第一个Markdown备用链接
        for (index, resource) in resources.enumerated() {
            let urlStr = resource.url.absoluteString.lowercased()
            guard urlStr.hasSuffix(".md") || urlStr.hasSuffix(".markdown") || urlStr.contains(".md?") else { continue }

            do {
                let content = try await HTMLDownloader.downloadAsyncContent(url: resource.url)
                // 去除HTML注释块（Apple Developer的alternate Markdown包含JSON元数据注释）
                let cleaned = stripHTMLComments(content)
                let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }

                // 用swift-markdown AST规范化
                let formatted = try normalizeMarkdown(trimmed, debug: debug, debugLog: &debugLog)
                guard !formatted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

                // 移除已使用的资源
                remaining.remove(at: index)
                if debug {
                    debugLog += "   📄 使用 alternate Markdown: \(resource.url.absoluteString)\n"
                }
                return (formatted, remaining)
            } catch {
                if debug {
                    debugLog += "   ⚠️  alternate Markdown 下载失败: \(resource.url.absoluteString)\n"
                }
            }
        }
        return (nil, remaining)
    }

    /// 下载异步资源中的文本内容并转换为Markdown
    /// .md / .markdown 文件直接作为Markdown追加，不包裹在代码块中
    private func downloadAndConvertAsyncContent(
        resources: [AsyncResource],
        options: ConversionOptions,
        warnings: inout [String],
        debug: Bool,
        debugLog: inout String
    ) async throws -> String {
        var result = ""
        var downloadCount = 0
        var skipCount = 0
        var errorCount = 0

        for resource in resources {
            guard resource.kind != .media else {
                skipCount += 1
                if let link = URLFilter.markdownLinkIfNonText(resource.url) {
                    result += link + "\n\n"
                }
                continue
            }

            // 跳过明显的非内容URL（CSS、header-footer、pricing、CDN worker等页面模块）
            let lowerPath = resource.url.absoluteString.lowercased()
            if lowerPath.hasSuffix(".css") || lowerPath.contains("header-footer")
               || lowerPath.contains("/pricing/") || lowerPath.contains("calculator.html")
               || lowerPath.contains("assets-cdn") || lowerPath.contains("/worker/") || lowerPath.contains("/cdn-cgi/") {
                skipCount += 1
                if debug {
                    debugLog += "   ⏭️  跳过非内容URL: \(resource.url.absoluteString)\n"
                }
                continue
            }

            do {
                let content = try await HTMLDownloader.downloadAsyncContent(url: resource.url)
                // 判断是否为Markdown文件（URL扩展名或内容特征）
                let isMarkdown = isMarkdownContent(url: resource.url, content: content)

                if content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).hasPrefix("<") {
                    // HTML内容：清洗后转Markdown，再用swift-markdown AST格式化保证块结构
                    let doc = try HTMLCleaner.clean(html: content)
                    let contentRoot = try HTMLCleaner.findContentRoot(in: doc)
                    let rawMD = try HTMLParser.convert(element: contentRoot, options: options)
                    let md = try normalizeMarkdown(rawMD, debug: debug, debugLog: &debugLog)
                    if !md.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty {
                        result += "\n\n---\n"
                        result += "> 异步内容来源: \(resource.url.absoluteString)\n\n"
                        result += md
                        downloadCount += 1
                    }
                } else if isMarkdown {
                    // Markdown文件——用swift-markdown AST格式化后再追加，保证块间有空行
                    if !content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty {
                        let formatted = try normalizeMarkdown(content, debug: debug, debugLog: &debugLog)
                        result += "\n\n---\n"
                        result += "> 异步内容来源: \(resource.url.absoluteString)\n\n"
                        result += formatted
                        downloadCount += 1
                    }
                } else {
                    // 纯文本/JSON等其他内容——代码块包裹
                    if !content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty {
                        result += "\n\n---\n"
                        result += "> 异步内容来源: \(resource.url.absoluteString)\n\n"
                        result += "```\n\(content)\n```"
                        downloadCount += 1
                    }
                }
            } catch DownloadError.nonTextContent {
                skipCount += 1
                if let link = URLFilter.markdownLinkIfNonText(resource.url) {
                    result += "\n\n" + link
                }
            } catch {
                errorCount += 1
                if debug {
                    warnings.append("异步资源下载失败 \(resource.url.absoluteString): \(error.localizedDescription)")
                }
            }
        }

        if debug {
            debugLog += "   下载成功: \(downloadCount), 跳过(非文本): \(skipCount), 失败: \(errorCount)\n"
        }

        return result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
    }

    /// 判断内容是否为Markdown格式（依据URL扩展名或内容特征）
    private func isMarkdownContent(url: URL, content: String) -> Bool {
        // 根据URL扩展名判断
        let ext = url.pathExtension.lowercased()
        if ext == "md" || ext == "markdown" || ext == "mkd" || ext == "mkdn" {
            return true
        }
        // 根据内容特征判断——以 # 开头或包含Markdown语法特征
        let trimmed = content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("##") {
            return true
        }
        // URL包含 /raw/ 或 /blob/ 的GitHub原始内容路径
        let path = url.path.lowercased()
        if path.contains("/raw/") || path.contains("/blob/") {
            return true
        }
        return false
    }

    // MARK: - 文档构建

    /// 构建最终Markdown文档，包含SEO友好的元数据头部和主体内容
    private func buildDocument(
        title: String,
        sourceURL: URL,
        description: String?,
        markdown: String,
        asyncResources: [AsyncResource]
    ) -> String {
        var doc = ""
        // 一级标题含关键词——搜索引擎权重最高
        doc += "# \(title)\n\n"
        // SEO 描述——搜索引擎作为摘要展示
        if let desc = description, !desc.isEmpty {
            doc += "\(desc)\n\n"
        }
        // 来源URL元数据
        doc += "> 原文地址: \(sourceURL.absoluteString)\n"
        if !asyncResources.isEmpty {
            let textCount = asyncResources.filter { $0.kind == .possibleText || $0.kind == .unknown }.count
            if textCount > 0 {
                doc += "> 包含 \(textCount) 条异步加载的文本内容\n"
            }
        }
        doc += "\n"
        doc += markdown
        return doc
    }
}
