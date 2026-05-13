import Foundation
import ArgumentParser
import Web2Markdown

// MARK: - web2md 命令行工具

/// 将网页URL内容转换为Markdown文档的命令行工具
///
/// 使用示例：
/// ```bash
/// web2md https://example.com
/// web2md https://example.com --output result.md
/// web2md https://example.com --no-images --no-async
/// web2md https://example.com --debug
/// ```
@main
struct Web2MD: AsyncParsableCommand {
    // MARK: 命令元数据

    static let configuration = CommandConfiguration(
        commandName: "web2md",
        abstract: "将网页URL的HTML内容转换为Markdown格式文档",
        discussion: """
        下载指定URL的HTML页面，清洗广告和导航等无关内容，
        将正文转换为Markdown格式并输出。

        支持提取页面异步加载的内容（通过JXKit执行JavaScript），
        并过滤非文本资源（图片、视频等只保留链接引用）。

        示例:
          web2md https://example.com
          web2md https://example.com --output result.md
          web2md https://example.com --no-images --timeout 30
          web2md https://example.com --debug
        """
    )

    // MARK: 参数

    /// 要转换的网页URL
    @Argument(help: "要转换的网页URL")
    var url: String

    /// 输出文件路径（可选，不指定则输出到stdout）
    @Option(name: .shortAndLong, help: "输出Markdown文件路径")
    var output: String?

    /// 是否不保留图片（默认保留为 ![]() 格式）
    @Flag(name: .long, help: "不保留图片（移除Markdown中的图片引用）")
    var noImages = false

    /// 是否不提取异步内容
    @Flag(name: .long, help: "不提取页面异步加载的内容")
    var noAsync = false

    /// 是否不过滤广告
    @Flag(name: .long, help: "不过滤广告和导航元素")
    var noFilter = false

    /// 是否启用调试模式（输出转换过程详细信息到stderr）
    @Flag(name: .long, help: "启用调试模式（输出转换过程详细信息到stderr）")
    var debug = false

    /// 异步内容请求超时时间
    @Option(name: .shortAndLong, help: "异步内容请求超时（秒）")
    var timeout: Double = 10.0

    // MARK: 主执行方法

    mutating func run() async throws {
        // 验证URL格式
        guard let targetURL = URL(string: url) else {
            throw ValidationError("无效的URL: \(url)")
        }
        // 确保URL有协议前缀
        guard targetURL.scheme == "http" || targetURL.scheme == "https" else {
            throw ValidationError("URL必须以http://或https://开头: \(url)")
        }

        // 创建转换器配置
        let options = ConversionOptions(
            baseURL: targetURL,
            keepImages: !noImages,
            filterAds: !noFilter,
            includeAsyncContent: !noAsync,
            asyncContentTimeout: timeout,
            debug: debug
        )

        let converter = Web2Markdown()

        let finalResult = try await converter.convert(url: targetURL, options: options)

        // 调试信息输出到stderr（不污染stdout的Markdown内容）
        if debug {
            let debugData = finalResult.debugInfo.data(using: .utf8) ?? Data()
            FileHandle.standardError.write(debugData)
            FileHandle.standardError.write("\n".data(using: .utf8) ?? Data())
        }

        // 输出Markdown内容
        let outputText = finalResult.markdown

        if let outputPath = output {
            // 写入文件
            let outputURL = URL(fileURLWithPath: outputPath)
            try outputText.write(to: outputURL, atomically: true, encoding: .utf8)
            print("✅ 已保存到: \(outputURL.path)")

            // 警告信息输出到stderr
            for warning in finalResult.warnings {
                let warningLine = "⚠️  \(warning)\n"
                if let data = warningLine.data(using: .utf8) {
                    FileHandle.standardError.write(data)
                }
            }
        } else {
            // Markdown内容输出到stdout
            print(outputText)

            // 警告输出到stderr（避免污染stdout的Markdown内容）
            if !finalResult.warnings.isEmpty {
                for warning in finalResult.warnings {
                    let warningLine = "⚠️  \(warning)\n"
                    if let data = warningLine.data(using: .utf8) {
                        FileHandle.standardError.write(data)
                    }
                }
            }
        }
    }
}
