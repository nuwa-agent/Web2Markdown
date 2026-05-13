import Foundation
import SwiftSoup
@preconcurrency import JXKit

// MARK: - 异步内容提取器：使用JXKit执行页面JS，捕获异步加载的资源URL

/// 通过JXKit JavaScript引擎执行页面中的内联脚本，
/// 注入钩子拦截fetch/XHR调用，提取异步加载的内容URL。
/// 同时下载外部JS脚本文件，用正则提取其中的URL字面量。
enum AsyncContentExtractor {

    // MARK: JXKit引擎实例——复用提高性能

    /// 共享的JXKit引擎实例（在同步上下文中使用，外部通过信号量保护）
    nonisolated(unsafe) private static let jxContext = JXContext()

    // MARK: - 注入的JavaScript代码

    /// 在页面脚本执行前注入的全局钩子——拦截fetch和XMLHttpRequest，收集URL
    private static let injectHookJS = """
    (function() {
        if (typeof __web2md_captured_urls === 'undefined') {
            __web2md_captured_urls = [];
        }

        const _fetch = fetch;
        const _XHROpen = XMLHttpRequest.prototype.open;

        fetch = function(url, options) {
            try {
                if (typeof url === 'string') {
                    __web2md_captured_urls.push(url);
                } else if (url && typeof url.url === 'string') {
                    __web2md_captured_urls.push(url.url);
                }
            } catch(e) {}
            return _fetch.apply(this, arguments);
        };

        XMLHttpRequest.prototype.open = function(method, url) {
            try {
                if (typeof url === 'string') {
                    __web2md_captured_urls.push(url);
                }
            } catch(e) {}
            return _XHROpen.apply(this, arguments);
        };

        const _sendBeacon = navigator.sendBeacon;
        navigator.sendBeacon = function(url, data) {
            try {
                if (typeof url === 'string') {
                    __web2md_captured_urls.push(url);
                }
            } catch(e) {}
            return _sendBeacon.apply(this, arguments);
        };
    })();
    """

    /// 执行完成后获取收集到的URL列表
    private static let collectURLsJS = """
    (function() {
        if (typeof __web2md_captured_urls === 'undefined') {
            return JSON.stringify([]);
        }
        var unique = [];
        var seen = {};
        for (var i = 0; i < __web2md_captured_urls.length; i++) {
            var url = __web2md_captured_urls[i];
            if (!seen[url]) {
                seen[url] = true;
                unique.push(url);
            }
        }
        return JSON.stringify(unique);
    })();
    """

    /// 如果JS环境中没有fetch和XHR，提供最小化polyfill避免脚本报错
    private static let polyfillJS = """
    (function() {
        if (typeof fetch === 'undefined') {
            fetch = function() { return Promise.reject(new Error('fetch not available')); };
        }
        if (typeof XMLHttpRequest === 'undefined') {
            XMLHttpRequest = function() {};
            XMLHttpRequest.prototype.open = function() {};
            XMLHttpRequest.prototype.send = function() {};
            XMLHttpRequest.prototype.setRequestHeader = function() {};
        }
        if (typeof navigator === 'undefined') {
            navigator = { sendBeacon: function() {} };
        }
        if (typeof console === 'undefined') {
            console = { log: function() {}, error: function() {}, warn: function() {} };
        }
        if (typeof Promise === 'undefined') {
            Promise = function(executor) { executor(function(){},function(){}); };
            Promise.reject = function() { return { then: function() {} }; };
        }
        if (typeof JSON === 'undefined') {
            JSON = { stringify: function(o) { return '[]'; }, parse: function(s) { return []; } };
        }
        if (typeof window === 'undefined') {
            window = {};
        }
        if (typeof document === 'undefined') {
            document = {
                querySelector: function() { return null; },
                querySelectorAll: function() { return []; },
                getElementById: function() { return null; },
                getElementsByClassName: function() { return []; },
                getElementsByTagName: function() { return []; },
                createElement: function() { return { style: {}, setAttribute: function(){} }; },
                body: { appendChild: function(){}, children: [] },
                head: { appendChild: function(){}, children: [] },
                location: { href: '' },
                addEventListener: function() {},
            };
        }
        if (typeof location === 'undefined') {
            location = { href: '', protocol: 'https:', host: '', pathname: '/' };
        }
        if (typeof setTimeout === 'undefined') {
            setTimeout = function(fn, delay) { if (typeof fn === 'function') fn(); return 0; };
        }
        if (typeof setInterval === 'undefined') {
            setInterval = function() { return 0; };
        }
        if (typeof clearTimeout === 'undefined') {
            clearTimeout = function() {};
        }
        if (typeof clearInterval === 'undefined') {
            clearInterval = function() {};
        }
        if (typeof self === 'undefined') {
            self = window;
        }
        if (typeof globalThis === 'undefined') {
            globalThis = window;
        }
    })();
    """

    // MARK: - 从HTML的script标签提取JS URL

    /// 从HTML中提取所有外部脚本的src URL
    /// - Parameter doc: 清洗后的Document
    /// - Returns: 外部脚本URL列表
    static func extractExternalScriptURLs(from doc: Document) throws -> [URL] {
        var urls: [URL] = []
        let scripts = try doc.select("script[src]")
        for script in scripts {
            let src = try script.attr("src")
            guard !src.isEmpty else { continue }
            if let url = URL(string: src) {
                urls.append(url)
            }
        }
        return urls
    }

    // MARK: - 从script标签提取内联JS中的URL

    /// 使用正则从内联JS代码中提取URL字符串（只提取明确的http/https URL和相对路径）
    /// - Parameter jsCode: 内联JavaScript代码
    /// - Returns: 提取到的URL列表
    static func extractURLsFromInlineJS(_ jsCode: String) -> [String] {
        var urls: Set<String> = []
        let patterns = [
            // 绝对URL：http:// 或 https:// 开头
            #"https?://[^\s"'<>\[\]]+"#,
            // 相对路径：以/开头，后跟路径字符
            #"(?<=["'\s])(/[a-zA-Z0-9._\-/%?=&@#+]+\.(?:html?|json|xml|md|txt|js|css|yml|yaml)(?:[?#][^\s"'<>]*)?)"#,
            // fetch/XMLHttpRequest 调用中的URL字符串参数
            #"(?:fetch|axios\.\w+|\.ajax)\s*\(\s*["']([^"']+)["']"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(jsCode.startIndex..., in: jsCode)
                let matches = regex.matches(in: jsCode, options: [], range: range)
                for match in matches {
                    // 根据pattern决定取哪个group
                    let captureIndex = pattern.hasPrefix("https?://") ? 0 : 1
                    if captureIndex < match.numberOfRanges,
                       let captureRange = Range(match.range(at: captureIndex), in: jsCode) {
                        let urlStr = String(jsCode[captureRange])
                        if isValidURL(urlStr) {
                            urls.insert(urlStr)
                        }
                    }
                }
            }
        }
        return Array(urls)
    }

    /// 验证字符串是否像真实的URL（排除单词/符号等假阳性）
    private static func isValidURL(_ urlStr: String) -> Bool {
        // 绝对URL必须包含 ://
        if urlStr.hasPrefix("http://") || urlStr.hasPrefix("https://") {
            // 去掉协议后至少还有域名部分
            let rest = urlStr.dropFirst(urlStr.hasPrefix("https://") ? 8 : 7)
            // 排除没有域名的情况（如 "https://" 后面是特殊字符）
            if rest.isEmpty || rest.count < 2 { return false }
            return true
        }
        // 相对路径验证：以/开头且有文件扩展名或路径段
        if urlStr.hasPrefix("/") {
            // 排除单字符路径如 "/"
            if urlStr.count <= 1 { return false }
            // 排除显然不是路径的如 "/stroke" 后面直接结束（太短且无扩展名）
            let hasExtension = urlStr.contains(".")
            let pathSegments = urlStr.split(separator: "/")
            if pathSegments.count >= 2 || hasExtension { return true }
            // 单段路径但足够长（如 /api/...）
            return urlStr.contains("/") && urlStr.count > 5
        }
        return false
    }

    /// 验证从内联JS中提取的URL是否为可能的异步数据端点
    /// 内联JS通常包含JSON-LD、配置等元数据URL，需要更严格过滤
    private static func isValidInlineExtractedURL(_ urlStr: String, pageURL: URL) -> Bool {
        // 基本URL有效性检查
        guard isValidURL(urlStr) else { return false }

        // 相对路径——强烈信号，保留（如 /api/data, /behrang/.../readme）
        if urlStr.hasPrefix("/") {
            // 排除Cloudflare挑战脚本、CSS、header-footer等基础设施路径
            let lowerPath = urlStr.lowercased()
            if lowerPath.contains("/cdn-cgi/") || lowerPath.contains("/challenge-platform/") { return false }
            if lowerPath.hasSuffix(".css") { return false }
            if lowerPath.contains("header-footer") { return false }
            return true
        }

        // 绝对URL——只保留同域且有数据特征的URL
        guard urlStr.hasPrefix("http://") || urlStr.hasPrefix("https://") else { return false }
        guard let url = URL(string: urlStr) else { return false }

        // 排除页面自身URL
        if url.absoluteString == pageURL.absoluteString { return false }

        // 排除JSON-LD / Schema.org 上下文和元数据站点
        let metadataHosts = ["schema.org", "swift.org", "apple.com", "ogp.me"]
        if let host = url.host {
            for mh in metadataHosts {
                if host == mh || host.hasSuffix("." + mh) { return false }
            }
        }

        // 同域绝对URL：必须像数据端点（含文件名扩展名或API路径特征）
        let pageHost = pageURL.host ?? ""
        let urlHost = url.host ?? ""
        if urlHost == pageHost {
            let path = url.path.lowercased()
            // GitHub/Cloudflare CDN/worker 内部脚本——非异步数据内容
            if path.contains("assets-cdn") || path.contains("/worker/") || path.contains("/cdn-cgi/") { return false }
            // 必须有文件扩展名或类似数据端点的路径模式
            let dataExtensions = [".html", ".json", ".xml", ".md", ".txt", ".csv", ".yaml", ".yml", ".rss", ".atom"]
            for ext in dataExtensions {
                if path.hasSuffix(ext) || path.contains(ext + "?") { return true }
            }
            if path.contains("/readme") || path.contains("/api/") || path.contains("/data/") { return true }
            // 没有数据特征的同域URL（如 /behrang/YamlSwift 这种导航页面）不提取
            return false
        }

        // 跨域URL：只保留明显的API/数据端点
        let path = url.path.lowercased()
        if path.contains("/api/") || path.contains("/data/") { return true }
        // 跨域的非API URL（如 github.com/xx/xx 地址）极可能是引用链接而非异步内容
        return false
    }

    // MARK: - URL解析辅助

    /// 将URL字符串解析为绝对URL（相对路径基于pageURL解析）
    /// - Parameters:
    ///   - urlStr: URL字符串（可能是相对路径或绝对URL）
    ///   - pageURL: 页面URL作为基准
    /// - Returns: 绝对URL，保证有host和scheme；解析失败返回nil
    static func resolveToAbsoluteURL(_ urlStr: String, pageURL: URL) -> URL? {
        // 规范化URL：修复Apple Developer等服务器产生的 /.md 路径错误（应为 .md）
        var normalized = urlStr
        if normalized.contains("/.md") {
            normalized = normalized.replacingOccurrences(of: "/.md", with: ".md")
        }
        // 已经是绝对URL（有host有scheme）直接返回
        if let url = URL(string: normalized), url.scheme != nil, url.host != nil, !url.host!.isEmpty {
            return url
        }
        // 相对路径——基于pageURL解析，取absoluteURL确保有完整scheme+host
        guard let resolved = URL(string: normalized, relativeTo: pageURL) else { return nil }
        let absoluteURL = resolved.absoluteURL
        guard absoluteURL.host != nil, !absoluteURL.host!.isEmpty else { return nil }
        return absoluteURL
    }

    // MARK: - 从HTML元素属性中提取URL

    /// 从HTML元素的data-*属性中提取可能的异步内容URL
    /// 例如 data-url, data-src, data-href, data-load 等
    static func extractURLsFromDataAttributes(from doc: Document) throws -> [String] {
        var urls: Set<String> = []
        let elements = try doc.select("[data-url],[data-src],[data-href],[data-load],[data-source],[data-endpoint],[data-api],[data-content]")
        for element in elements {
            let attrNames = ["data-url", "data-src", "data-href", "data-load", "data-source", "data-endpoint", "data-api", "data-content"]
            for attr in attrNames {
                let value = try element.attr(attr)
                if !value.isEmpty && (value.hasPrefix("http") || value.hasPrefix("/") || value.contains(".")) {
                    urls.insert(value)
                }
            }
        }
        return Array(urls)
    }

    /// 从turbo-frame及alternate link等HTML元素中提取异步加载的URL
    static func extractURLsFromAsyncElements(from doc: Document) throws -> [String] {
        var urls: Set<String> = []
        // turbo-frame 的 src 属性指向异步加载的HTML片段
        let turboFrames = try doc.select("turbo-frame[src]")
        for frame in turboFrames {
            let src = try frame.attr("src")
            if !src.isEmpty { urls.insert(src) }
        }
        // 提取HTML元素中 data-url/data-src 等属性指向的异步内容URL
        let dataElements = try doc.select("[data-url], [data-src], [data-href]")
        for element in dataElements {
            for attr in ["data-url", "data-src", "data-href"] {
                let value = try element.attr(attr)
                if !value.isEmpty && (value.hasPrefix("http") || value.hasPrefix("/")) {
                    urls.insert(value)
                }
            }
        }
        // 提取 <link rel="alternate" type="text/markdown"> ——
        // Apple Developer等纯CSR页面在head中提供Markdown版本的内容
        let alternateLinks = try doc.select("link[rel='alternate'][type='text/markdown']")
        for link in alternateLinks {
            let href = try link.attr("href")
            if !href.isEmpty { urls.insert(href) }
        }
        // 提取 <link rel="llms" type="text/plain"> ——
        // 新一代AI友好标准，通过llms.txt索引暴露静态Markdown文件路径
        let llmsLinks = try doc.select("link[rel='llms']")
        for link in llmsLinks {
            let href = try link.attr("href")
            if !href.isEmpty { urls.insert(href) }
        }
        return Array(urls)
    }

    /// 判断URL是否为噪声URL（CSS、header-footer、pricing等非内容页面）
    static func isNoiseAsyncURL(_ urlStr: String) -> Bool {
        let lower = urlStr.lowercased()
        if lower.hasSuffix(".css") { return true }
        if lower.contains("header-footer") { return true }
        if lower.contains("/pricing/") || lower.contains("calculator.html") { return true }
        // GitHub/Cloudflare 等 CDN/worker 内部脚本
        if lower.contains("assets-cdn") || lower.contains("/worker/") || lower.contains("/cdn-cgi/") { return true }
        return false
    }

    // MARK: - 下载外部JS脚本并提取URL

    /// 下载外部JS脚本文件，用JXKit执行以触发fetch/XHR钩子
    static func extractURLsFromExternalScript(scriptURL: URL, pageURL: URL) async -> [AsyncResource] {
        // 外部JS通过JXKit.eval执行，钩子会自动收集fetch/XHR URL（收集逻辑在extractAsyncResources中统一处理）

        do {
            let resolvedURL: URL
            if scriptURL.scheme?.isEmpty ?? true {
                if let resolved = URL(string: scriptURL.absoluteString, relativeTo: pageURL) {
                    resolvedURL = resolved
                } else {
                    return []
                }
            } else {
                resolvedURL = scriptURL
            }

            let jsCode = try await HTMLDownloader.downloadAsyncContent(url: resolvedURL)

            // 用JXKit执行外部JS——钩子拦截真正的fetch/XHR调用收集URL
            // 不进行正则扫描：外部JS中的URL字面量多数是库配置/依赖声明而非异步请求
            do {
                _ = try jxContext.eval(jsCode)
            } catch {
            }
        } catch {
        }

        return []
    }

    /// 判断URL是否可能是异步数据端点（排除库文档、官网、CDN等非数据URL）
    private static func isValidAsyncContentURL(_ urlStr: String) -> Bool {
        // CSS文件不是异步数据内容
        if urlStr.lowercased().hasSuffix(".css") { return false }
        // header-footer等页面模块不是异步数据内容
        let lower = urlStr.lowercased()
        if lower.contains("header-footer") { return false }
        if lower.contains("/pricing/") || lower.contains("calculator.html") { return false }
        // GitHub/Cloudflare 等 CDN/worker 内部脚本
        if lower.contains("assets-cdn") || lower.contains("/worker/") || lower.contains("/cdn-cgi/") { return false }
        // 相对路径是强烈信号
        if urlStr.hasPrefix("/") { return true }
        guard urlStr.hasPrefix("http") else { return false }
        // 排除已知文档/官网域名
        let noiseDomains = [
            "github.com/highlightjs", "highlight.js.org",
            "www.w3.org", "w3.org",
            "lodash.com", "jquery.org", "jquery.com",
            "underscorejs.org", "en.wikipedia.org", "wikipedia.org",
            "openjsf.org", "opensource.org",
            "tldrlegal.com", "engelschall.com",
            "chevrotain.io", "langium.org", "vega.github.io",
            "turbo.hotwired.dev", "github.com/highlightjs",
            "cloudflareinsights.com", "github.com/mermaid-js",
            "github.com/uuidjs", "github.com/markedjs",
            "github.com/jquery", "github.com/nodeca",
            "github.com/chevrotain",
        ]
        for domain in noiseDomains {
            if urlStr.contains(domain) { return false }
        }
        // 保留可能的数据端点URL
        return true
    }

    // MARK: - 使用JXKit执行页面脚本并收集URL（同步部分：内联JS + 属性提取）

    /// 处理内联JS和HTML属性的同步URL提取
    private static func extractInlineAndHookResources(from doc: Document, pageURL: URL) throws -> [AsyncResource] {
        var resources: [AsyncResource] = []

        // 注入polyfill和钩子代码，建立拦截环境
        _ = try jxContext.eval(polyfillJS)
        _ = try jxContext.eval(injectHookJS)

        // 提取所有内联script内容，用JXKit执行（钩子捕获真正的fetch/XHR调用）
        let scripts = try doc.select("script:not([src])")
        for script in scripts {
            let jsCode = try script.html()
            guard !jsCode.isEmpty else { continue }
            // 在JXKit中执行脚本——钩子拦截真正的fetch/XHR调用收集URL
            // 不进行正则扫描：内联JS中的URL字面量多数是页面状态数据而非异步请求
            do {
                _ = try jxContext.eval(jsCode)
            } catch {
                // 执行失败不阻断流程
            }
        }

        // 提取HTML data-* 属性中的URL
        let attrURLs = try extractURLsFromDataAttributes(from: doc)
        for urlStr in attrURLs {
            guard !isNoiseAsyncURL(urlStr) else { continue }
            if let url = resolveToAbsoluteURL(urlStr, pageURL: pageURL) {
                if !resources.contains(where: { $0.url.absoluteString == url.absoluteString }) {
                    let kind: AsyncResource.ResourceKind = URLFilter.isTextURL(url) ? .possibleText : .media
                    resources.append(AsyncResource(url: url, source: "data_attr", kind: kind))
                }
            }
        }

        // 提取turbo-frame及README链接中的URL
        let asyncURLs = try extractURLsFromAsyncElements(from: doc)
        for urlStr in asyncURLs {
            guard !isNoiseAsyncURL(urlStr) else { continue }
            if let url = resolveToAbsoluteURL(urlStr, pageURL: pageURL) {
                if !resources.contains(where: { $0.url.absoluteString == url.absoluteString }) {
                    let kind: AsyncResource.ResourceKind = URLFilter.isTextURL(url) ? .possibleText : .media
                    resources.append(AsyncResource(url: url, source: "html_element", kind: kind))
                }
            }
        }

        // 收集JXKit钩子捕获到的URL
        let collectedJSON: String
        do {
            collectedJSON = try jxContext.eval(collectURLsJS).string
        } catch {
            collectedJSON = "[]"
        }
        if let data = collectedJSON.data(using: .utf8),
           let capturedURLs = try? JSONDecoder().decode([String].self, from: data) {
            for urlStr in capturedURLs {
                guard !isNoiseAsyncURL(urlStr) else { continue }
                if let url = resolveToAbsoluteURL(urlStr, pageURL: pageURL) {
                    if !resources.contains(where: { $0.url.absoluteString == url.absoluteString }) {
                        let kind: AsyncResource.ResourceKind = URLFilter.isTextURL(url) ? .possibleText : .media
                        resources.append(AsyncResource(url: url, source: "jxkit_hook", kind: kind))
                    }
                }
            }
        }

        return resources
    }

    // MARK: - 对外主入口：完整提取流程（同步+异步）

    /// 完整提取HTML中的异步资源URL（包括内联JS、外部JS、HTML属性）
    /// - Parameters:
    ///   - doc: 清洗前的SwiftSoup Document（需保留script标签）
    ///   - pageURL: 页面URL，用于解析相对路径
    /// - Returns: AsyncResource列表
    static func extractAsyncResources(from doc: Document, pageURL: URL) async throws -> [AsyncResource] {
        var resources: [AsyncResource] = []

        // 第一步：同步处理内联JS + HTML属性 + JXKit钩子捕获
        let inlineResources = try extractInlineAndHookResources(from: doc, pageURL: pageURL)
        resources.append(contentsOf: inlineResources)

        // 第二步：获取外部script标签的URL列表
        let externalScriptURLs = try extractExternalScriptURLs(from: doc)

        // 第三步：异步下载外部JS并提取URL（仅下载同域脚本避免大量库文件噪声）
        var externalResources: [AsyncResource] = []
        let pageHost = pageURL.host ?? ""
        for scriptURL in externalScriptURLs {
            // 只下载同域脚本（页面本身的JS最可能包含异步内容URL）
            let scriptHost = scriptURL.host ?? ""
            let isSameHost = scriptHost.isEmpty || scriptHost == pageHost
                || pageHost.hasSuffix(scriptHost) || scriptHost.hasSuffix(pageHost)
            if isSameHost {
                let extracted = await extractURLsFromExternalScript(scriptURL: scriptURL, pageURL: pageURL)
                externalResources.append(contentsOf: extracted)
            }
        }

        // 合并外部JS提取的结果（去重）
        for resource in externalResources {
            if !resources.contains(where: { $0.url.absoluteString == resource.url.absoluteString }) {
                resources.append(resource)
            }
        }

        // 第四步：再次收集JXKit钩子（外部JS执行后可能触发新URL）
        let collectedJSON: String
        do {
            collectedJSON = try jxContext.eval(collectURLsJS).string
        } catch {
            collectedJSON = "[]"
        }
        if let data = collectedJSON.data(using: .utf8),
           let capturedURLs = try? JSONDecoder().decode([String].self, from: data) {
            for urlStr in capturedURLs {
                guard !isNoiseAsyncURL(urlStr) else { continue }
                if let url = resolveToAbsoluteURL(urlStr, pageURL: pageURL) {
                    if !resources.contains(where: { $0.url.absoluteString == url.absoluteString }) {
                        let kind: AsyncResource.ResourceKind = URLFilter.isTextURL(url) ? .possibleText : .media
                        resources.append(AsyncResource(url: url, source: "jxkit_hook_external", kind: kind))
                    }
                }
            }
        }

        return resources
    }
}
