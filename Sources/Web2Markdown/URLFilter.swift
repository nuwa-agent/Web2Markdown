import Foundation

// MARK: - URL过滤器：区分文本和非文本资源

/// 根据文件扩展名和Content-Type判断资源是否为文本内容
enum URLFilter {

    // MARK: 非文本文件扩展名集合——这些扩展名对应的文件无法转成有效的Markdown文本

    /// 需要过滤掉的媒体/二进制文件扩展名
    private static let nonTextExtensions: Set<String> = [
        // 图片格式——非文本，在Markdown中用 ![]() 链接表示即可
        "jpg", "jpeg", "png", "gif", "bmp", "svg", "webp", "ico", "tiff", "tif", "heic", "heif", "avif",
        // 视频格式——非文本，无法转换
        "mp4", "webm", "avi", "mov", "mkv", "flv", "wmv", "m4v", "mpg", "mpeg", "3gp", "ogv",
        // 音频格式——非文本，无法转换
        "mp3", "wav", "ogg", "aac", "flac", "m4a", "wma", "opus",
        // 文档/二进制格式——非纯文本
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "zip", "tar", "gz", "rar", "7z",
        "exe", "dmg", "pkg", "apk", "ipa", "deb", "rpm",
        // 字体文件——非文本
        "woff", "woff2", "ttf", "otf", "eot",
        // CSS编译产物——非文本
        "map",
    ]

    /// 可以标记为链接的文本类型扩展名
    private static let textExtensions: Set<String> = [
        "html", "htm", "xhtml", "xml", "json", "txt", "md", "markdown", "rst",
        "csv", "tsv", "yaml", "yml", "toml", "ini", "cfg", "conf",
        "js", "mjs", "cjs", "ts", "jsx", "tsx", "css", "scss", "less",
        "py", "rb", "go", "rs", "java", "c", "cpp", "h", "hpp", "swift", "kt", "scala",
        "sh", "bash", "zsh", "fish", "ps1", "bat", "cmd",
    ]

    // MARK: - 公共方法

    /// 判断URL是否指向文本内容——先检查扩展名，不支持检查的默认视为文本
    /// - Parameter url: 要检查的URL
    /// - Returns: true表示是文本内容，可以下载并转换；false表示非文本，应作为链接处理
    static func isTextURL(_ url: URL) -> Bool {
        // 提取路径扩展名（不含点号），统一转为小写比较
        let ext = url.pathExtension.lowercased()
        // 无扩展名时默认视为文本（可能是API端点返回JSON/HTML）
        if ext.isEmpty { return true }
        // 非文本扩展名集合中存在则返回false
        if nonTextExtensions.contains(ext) { return false }
        // 其余情况（包括已知文本扩展名和未知扩展名）均视为文本
        return true
    }

    /// 根据HTTP响应的Content-Type判断是否为文本内容
    /// - Parameter contentType: HTTP响应头的Content-Type值
    /// - Returns: true表示是文本内容
    static func isTextContentType(_ contentType: String?) -> Bool {
        guard let ct = contentType?.lowercased() else {
            // 无法获取Content-Type时默认作为文本处理
            return true
        }
        // 文本类型的Content-Type均以此开头
        let textPrefixes = [
            "text/",
            "application/json",
            "application/xml",
            "application/javascript",
            "application/xhtml",
            "application/ld+json",
            "application/rss",
            "application/atom",
        ]
        // 匹配任一文本前缀即返回true
        return textPrefixes.contains { ct.hasPrefix($0) }
    }

    /// 综合判断：URL扩展名 + Content-Type双重检查（只对明显非文本的才拒绝）
    /// - Parameters:
    ///   - url: 资源URL
    ///   - contentType: HTTP Content-Type（可为nil）
    /// - Returns: true表示可下载为文本
    static func shouldDownloadAsText(url: URL, contentType: String?) -> Bool {
        // 扩展名检查——非文本扩展名直接拒绝
        if !isTextURL(url) { return false }
        // Content-Type检查——明确的非文本类型拒绝
        if !isTextContentType(contentType) { return false }
        return true
    }

    /// 获取URL在Markdown中的表示形式（文本URL返回需下载标记，非文本返回链接）
    /// - Parameter url: 资源URL
    /// - Returns: 文本URL返回nil表示需要下载处理，非文本URL返回Markdown链接字符串
    static func markdownLinkIfNonText(_ url: URL) -> String? {
        if isTextURL(url) { return nil }
        // 从路径最后一段提取文件名作为链接显示文本
        let displayName = url.lastPathComponent
        return "[\(displayName)](\(url.absoluteString))"
    }
}
