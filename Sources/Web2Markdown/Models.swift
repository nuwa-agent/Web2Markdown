import Foundation

// MARK: - 异步内容资源模型

/// 表示从页面JS中提取的异步加载资源
public struct AsyncResource {
    /// 资源的绝对URL
    public let url: URL
    /// 资源来源描述（例如：来自哪个脚本标签）
    public let source: String
    /// 资源类型推断
    public let kind: ResourceKind

    public enum ResourceKind {
        /// 可能是文本内容（HTML、JSON、纯文本等）
        case possibleText
        /// 非文本资源（图片、视频、音频等）
        case media
        /// 未知类型，需要下载后判断
        case unknown
    }
}

// MARK: - 转换配置选项

/// HTML转Markdown的全局配置
public struct ConversionOptions {
    /// 基础URL，用于解析页面中的相对路径
    public let baseURL: URL
    /// 是否保留图片（true=使用 ![]() 语法，false=跳过图片）
    public let keepImages: Bool
    /// 是否过滤广告和导航元素
    public let filterAds: Bool
    /// 是否提取并拼接异步加载的内容
    public let includeAsyncContent: Bool
    /// 异步内容请求超时（秒）
    public let asyncContentTimeout: TimeInterval
    /// 是否启用调试模式——输出转换过程详细信息
    public let debug: Bool

    /// 默认配置初始化
    public init(
        baseURL: URL,
        keepImages: Bool = true,
        filterAds: Bool = true,
        includeAsyncContent: Bool = true,
        asyncContentTimeout: TimeInterval = 10.0,
        debug: Bool = false
    ) {
        self.baseURL = baseURL
        self.keepImages = keepImages
        self.filterAds = filterAds
        self.includeAsyncContent = includeAsyncContent
        self.asyncContentTimeout = asyncContentTimeout
        self.debug = debug
    }
}

// MARK: - 转换结果

/// 转换结果
public struct ConversionResult {
    /// 生成的Markdown文档
    public let markdown: String
    /// 页面标题
    public let title: String
    /// 原始URL
    public let sourceURL: URL
    /// 最终页面URL（可能经过重定向后）
    public let finalURL: URL
    /// 合并的异步内容资源列表
    public let asyncResources: [AsyncResource]
    /// 转换过程中遇到的问题（信息性，不影响结果）
    public let warnings: [String]
    /// 调试信息（仅当ConversionOptions.debug=true时填充）
    public let debugInfo: String
}

// MARK: - 下载错误

/// 下载错误类型
enum DownloadError: LocalizedError {
    /// URL无效
    case invalidURL
    /// 非文本内容类型（Content-Type为媒体类型）
    case nonTextContent(contentType: String)
    /// 网络请求失败
    case networkError(Error)
    /// HTTP状态码错误
    case httpStatus(Int)
    /// 下载内容为空
    case emptyContent

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL无效"
        case .nonTextContent(let contentType):
            return "非文本内容类型: \(contentType)"
        case .networkError(let error):
            return "网络错误: \(error.localizedDescription)"
        case .httpStatus(let code):
            return "HTTP错误: \(code)"
        case .emptyContent:
            return "下载内容为空"
        }
    }
}

// MARK: - 转换错误

/// 转换过程错误
enum ConversionError: LocalizedError {
    /// HTML解析失败
    case parseError(String)
    /// 下载错误
    case downloadError(DownloadError)
    /// 转换失败
    case conversionFailed(String)
    /// 表转换失败
    case tableConversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .parseError(let detail):
            return "HTML解析失败: \(detail)"
        case .downloadError(let error):
            return error.localizedDescription
        case .conversionFailed(let detail):
            return "转换失败: \(detail)"
        case .tableConversionFailed(let detail):
            return "表格转换失败: \(detail)"
        }
    }
}
