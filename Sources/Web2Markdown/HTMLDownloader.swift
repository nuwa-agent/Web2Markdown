import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - HTML下载器：下载URL内容并过滤非文本资源

/// 负责下载HTML页面和异步文本资源
enum HTMLDownloader {

    // MARK: 共享URLSession——复用连接以提高性能

    /// 共享的URLSession实例，设置30秒请求超时，120秒资源超时
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    /// 浏览器 User-Agent —— 一些防爬网站根据UA返回不同内容（如盗版站将非浏览器UA重定向到伪装页）
    private static let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Web2Markdown/1.0"

    // MARK: - 下载HTML页面

    /// 下载URL指向的HTML页面内容
    /// - Parameter url: 页面URL
    /// - Returns: 元组。(HTML字符串, 最终URL（可能重定向后）, Content-Type)
    static func download(url: URL) async throws -> (html: String, finalURL: URL, contentType: String?) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        // 使用async/await方式获取响应数据
        let (data, response) = try await session.data(for: request)

        // 检查HTTP状态码——非2xx视为错误
        if let httpResponse = response as? HTTPURLResponse {
            let statusCode = httpResponse.statusCode
            guard (200...299).contains(statusCode) else {
                throw DownloadError.httpStatus(statusCode)
            }
        }

        // 获取最终URL（处理重定向后的地址）
        let finalURL = response.url ?? url
        // 提取Content-Type用于类型判断
        let contentType = (response as? HTTPURLResponse)?.allHeaderFields["Content-Type"] as? String

        // 检查内容类型是否为文本——非文本内容抛出错误
        guard URLFilter.isTextContentType(contentType) else {
            throw DownloadError.nonTextContent(contentType: contentType ?? "unknown")
        }

        // 将下载的数据转换为UTF-8字符串
        guard !data.isEmpty else {
            throw DownloadError.emptyContent
        }
        // 尝试UTF-8解码，失败则尝试其他编码
        if let html = String(data: data, encoding: .utf8) {
            return (html, finalURL, contentType)
        }
        // 回退到ASCII编码以兼容老旧页面
        if let html = String(data: data, encoding: .ascii) {
            return (html, finalURL, contentType)
        }
        // 使用非严格UTF-8解码作为最后手段
        if let html = String(data: data, encoding: .utf8) ?? String(bytes: data, encoding: .utf8) {
            return (html, finalURL, contentType)
        }
        throw DownloadError.emptyContent
    }

    // MARK: - 下载异步文本资源

    /// 下载异步资源URL的文本内容（已通过URLFilter过滤的文本URL）
    /// - Parameter url: 文本资源URL
    /// - Returns: 文本内容，如果是非文本则返回nil
    static func downloadAsyncContent(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/*,application/json,application/xml,*/*", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)

        // 检查HTTP状态码
        if let httpResponse = response as? HTTPURLResponse {
            let statusCode = httpResponse.statusCode
            guard (200...299).contains(statusCode) else {
                throw DownloadError.httpStatus(statusCode)
            }
        }

        // 提取Content-Type并验证是否为文本
        let contentType = (response as? HTTPURLResponse)?.allHeaderFields["Content-Type"] as? String
        // .md文件即使Content-Type为octet-stream也应接受（静态文件服务器常见问题）
        if !URLFilter.shouldDownloadAsText(url: url, contentType: contentType) {
            let ext = url.pathExtension.lowercased()
            if ext != "md" && ext != "markdown" {
                throw DownloadError.nonTextContent(contentType: contentType ?? "unknown")
            }
        }

        guard !data.isEmpty else { throw DownloadError.emptyContent }

        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        // 尝试ASCII回退
        if let text = String(data: data, encoding: .ascii) {
            return text
        }
        throw DownloadError.emptyContent
    }
}
