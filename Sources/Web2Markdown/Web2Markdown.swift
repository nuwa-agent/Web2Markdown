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

        // 使用提供的配置或基于URL创建默认配置
        let opts = options ?? ConversionOptions(baseURL: url)

        // 第一步：下载HTML页面内容
        let (html, finalURL, _) = try await HTMLDownloader.download(url: url)

        // 第二步：清洗HTML（移除脚本、广告、导航等）
        let cleanedDoc: HTMLDocument
        do {
            // 网页标题在清洗前提取（清洗可能误删title标签）
            cleanedDoc = try HTMLCleaner.clean(html: html)
        } catch {
            throw ConversionError.parseError("HTML清洗失败: \(error.localizedDescription)")
        }

        // 第三步：提取页面标题
        let title = extractTitle(from: cleanedDoc) ?? finalURL.absoluteString

        // 第四步：定位正文容器并转换为Markdown
        let contentRoot = try HTMLCleaner.findContentRoot(in: cleanedDoc)
        let rawMarkdown = try HTMLParser.convert(element: contentRoot, options: opts)

        // 第五步：使用swift-markdown的AST验证和规范化Markdown
        let normalizedMarkdown = try normalizeMarkdown(rawMarkdown)

        // 第六步：提取异步内容URL
        var asyncResources: [AsyncResource] = []
        if opts.includeAsyncContent {
            do {
                asyncResources = try AsyncContentExtractor.extractAsyncResources(from: cleanedDoc, pageURL: finalURL)
            } catch {
                // 异步内容提取失败不影响主体转换结果
                warnings.append("异步内容提取失败: \(error.localizedDescription)")
            }
        }

        // 第七步：下载异步文本内容并转换为Markdown，拼接到末尾
        var allMarkdown = normalizedMarkdown
        let asyncMarkdown = try await downloadAndConvertAsyncContent(
            resources: asyncResources,
            options: opts,
            warnings: &warnings
        )
        if !asyncMarkdown.isEmpty {
            allMarkdown += "\n\n" + asyncMarkdown
        }

        // 第八步：构建完整文档元数据头部
        let fullMarkdown = buildDocument(
            title: title,
            sourceURL: finalURL,
            markdown: allMarkdown,
            asyncResources: asyncResources
        )

        return ConversionResult(
            markdown: fullMarkdown,
            title: title,
            sourceURL: url,
            finalURL: finalURL,
            asyncResources: asyncResources,
            warnings: warnings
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
            // 回退到h1标签
            if let h1 = try doc.select("h1").first() {
                let text = try h1.text().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        } catch {
            // 提取失败不影响主流程
        }
        return nil
    }

    // MARK: - Markdown规范化（使用swift-markdown处理AST）

    /// 使用swift-markdown的Document解析并重新格式化Markdown，
    /// 确保输出格式规范、AST结构正确
    private func normalizeMarkdown(_ raw: String) throws -> String {
        // 使用swift-markdown的Document解析原始Markdown为AST
        let document = Markdown.Document(parsing: raw)
        // 将AST格式化为规范Markdown输出
        // Document的format方法输出标准格式Markdown
        return document.format()
    }

    // MARK: - 异步内容下载与转换

    /// 下载异步资源中的文本内容并转换为Markdown
    /// - Returns: 拼接好的Markdown字符串（含---分隔线和来源URL说明）
    private func downloadAndConvertAsyncContent(
        resources: [AsyncResource],
        options: ConversionOptions,
        warnings: inout [String]
    ) async throws -> String {
        var result = ""

        for resource in resources {
            // 跳过已知的非文本资源
            guard resource.kind != .media else {
                if let link = URLFilter.markdownLinkIfNonText(resource.url) {
                    // 非文本资源转为Markdown链接
                    result += link + "\n\n"
                }
                continue
            }

            do {
                // 下载文本内容
                let content = try await HTMLDownloader.downloadAsyncContent(url: resource.url)

                // 根据Content-Type判断如何转换
                if content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).hasPrefix("<") {
                    // 内容以<开头，视为HTML，清洗后转换为Markdown
                    let doc = try HTMLCleaner.clean(html: content)
                    let contentRoot = try HTMLCleaner.findContentRoot(in: doc)
                    let md = try HTMLParser.convert(element: contentRoot, options: options)
                    if !md.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty {
                        // 每条异步内容前加分隔线和来源说明
                        result += "\n\n---\n"
                        result += "> 异步内容来源: \(resource.url.absoluteString)\n\n"
                        result += md
                    }
                } else {
                    // 纯文本/JSON内容，直接作为代码块追加
                    if !content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty {
                        result += "\n\n---\n"
                        result += "> 异步内容来源: \(resource.url.absoluteString)\n\n"
                        result += "```\n\(content)\n```"
                    }
                }
            } catch DownloadError.nonTextContent {
                // 预期内的非文本错误，转为链接
                if let link = URLFilter.markdownLinkIfNonText(resource.url) {
                    result += "\n\n" + link
                }
            } catch {
                // 其他下载错误记录警告但不打断流程
                warnings.append("异步资源下载失败 \(resource.url.absoluteString): \(error.localizedDescription)")
            }
        }

        return result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
    }

    // MARK: - 文档构建

    /// 构建最终Markdown文档，包含元数据头部和主体内容
    private func buildDocument(
        title: String,
        sourceURL: URL,
        markdown: String,
        asyncResources: [AsyncResource]
    ) -> String {
        var doc = ""
        // 一级标题：页面标题
        doc += "# \(title)\n\n"
        // 来源URL元数据
        doc += "> 原文地址: \(sourceURL.absoluteString)\n"
        if !asyncResources.isEmpty {
            let textCount = asyncResources.filter { $0.kind == .possibleText }.count
            if textCount > 0 {
                doc += "> 包含 \(textCount) 条异步加载的文本内容\n"
            }
        }
        doc += "\n"
        doc += markdown
        return doc
    }
}
