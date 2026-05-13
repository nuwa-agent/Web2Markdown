import Foundation
import SwiftSoup
@preconcurrency import JXKit

// MARK: - 异步内容提取器：使用JXKit执行页面JS，捕获异步加载的资源URL

/// 通过JXKit JavaScript引擎执行页面中的内联脚本，
/// 注入钩子拦截fetch/XHR调用，提取异步加载的内容URL
enum AsyncContentExtractor {

    // MARK: JXKit引擎实例——复用提高性能

    /// 共享的JXKit引擎实例（在同步上下文中使用，外部通过信号量保护）
    nonisolated(unsafe) private static let jxContext = JXContext()

    // MARK: - 注入的JavaScript代码

    /// 在页面脚本执行前注入的全局钩子——拦截fetch和XMLHttpRequest，收集URL
    private static let injectHookJS = """
    (function() {
        // 初始化全局URL收集数组
        if (typeof __web2md_captured_urls === 'undefined') {
            __web2md_captured_urls = [];
        }

        // 保存原始函数引用
        const _fetch = fetch;
        const _XHROpen = XMLHttpRequest.prototype.open;

        // 劫持fetch函数——记录请求URL
        fetch = function(url, options) {
            try {
                if (typeof url === 'string') {
                    __web2md_captured_urls.push(url);
                } else if (url && typeof url.url === 'string') {
                    __web2md_captured_urls.push(url.url);
                }
            } catch(e) {}
            // 实际发起请求不阻塞
            return _fetch.apply(this, arguments);
        };

        // 劫持XMLHttpRequest.prototype.open——记录URL
        XMLHttpRequest.prototype.open = function(method, url) {
            try {
                if (typeof url === 'string') {
                    __web2md_captured_urls.push(url);
                }
            } catch(e) {}
            return _XHROpen.apply(this, arguments);
        };

        // 同时监听DOM API中的网络请求——sendBeacon等方法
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
        // 去重后返回JSON数组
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
            Promise = function(executor) { executor(function(){}, function(){}); };
            Promise.reject = function() { return { then: function() {} }; };
        }
        if (typeof JSON === 'undefined') {
            JSON = { stringify: function(o) { return '[]'; }, parse: function(s) { return []; } };
        }
        if (typeof window === 'undefined') {
            window = {};
        }
    })();
    """

    // MARK: - 从HTML的script标签提取JS URL

    /// 从HTML中提取所有外部脚本的src URL
    /// - Parameter doc: 清洗后的Document
    /// - Returns: 外部脚本URL列表
    static func extractExternalScriptURLs(from doc: Document) throws -> [URL] {
        var urls: [URL] = []
        // 选择所有带src属性的script标签
        let scripts = try doc.select("script[src]")
        for script in scripts {
            let src = try script.attr("src")
            guard !src.isEmpty else { continue }
            // 解析为URL
            if let url = URL(string: src) {
                urls.append(url)
            }
        }
        return urls
    }

    // MARK: - 从script标签提取内联JS中的URL

    /// 使用正则从内联JS代码中提取URL字符串
    /// - Parameter jsCode: 内联JavaScript代码
    /// - Returns: 提取到的URL列表
    static func extractURLsFromInlineJS(_ jsCode: String) -> [String] {
        var urls: Set<String> = []
        // 匹配常见的URL模式：fetch("url"), url: "url", 'url', 等
        let patterns = [
            #"(?:fetch|get|post|put|delete|ajax)\s*\(\s*["']([^"']+)["']"#,
            #"["'](https?://[^"']+)["']"#,
            #"(?:url|src|href|endpoint|api|resource)\s*:\s*["']([^"']+)["']"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(jsCode.startIndex..., in: jsCode)
                let matches = regex.matches(in: jsCode, options: [], range: range)
                for match in matches {
                    if let captureRange = Range(match.range(at: 1), in: jsCode) {
                        urls.insert(String(jsCode[captureRange]))
                    }
                }
            }
        }
        return Array(urls)
    }

    // MARK: - 使用JXKit执行页面脚本并收集URL

    /// 使用JXKit执行HTML中的内联JS并收集异步请求URL
    /// - Parameters:
    ///   - doc: 清洗后的SwiftSoup Document
    ///   - pageURL: 页面URL，用于解析相对路径
    /// - Returns: AsyncResource列表
    static func extractAsyncResources(from doc: Document, pageURL: URL) throws -> [AsyncResource] {
        var resources: [AsyncResource] = []

        // 第一步：注入polyfill和钩子代码，建立拦截环境
        _ = try jxContext.eval(polyfillJS)
        _ = try jxContext.eval(injectHookJS)

        // 第二步：提取所有内联script内容并逐条执行
        let scripts = try doc.select("script:not([src])")
        for script in scripts {
            let jsCode = try script.html()
            guard !jsCode.isEmpty else { continue }
            // 使用正则从JS代码中提取硬编码的URL（补充JXKit执行不到的URL）
            let inlineURLs = extractURLsFromInlineJS(jsCode)
            for urlStr in inlineURLs {
                if let url = URL(string: urlStr) {
                    resources.append(AsyncResource(url: url, source: "inline_js_regex", kind: .unknown))
                }
            }
            // 在JXKit中执行脚本——可能触发fetch/XHR钩子
            do {
                _ = try jxContext.eval(jsCode)
            } catch {
                // 单条脚本执行失败不阻断整体流程（JS依赖DOM可能导致报错）
            }
        }

        // 第三步：收集钩子捕获到的URL
        let collectedJSON: String
        do {
            collectedJSON = try jxContext.eval(collectURLsJS).string
        } catch {
            collectedJSON = "[]"
        }
        if let data = collectedJSON.data(using: .utf8),
           let capturedURLs = try? JSONDecoder().decode([String].self, from: data) {
            for urlStr in capturedURLs {
                // 解析URL，支持相对路径转绝对路径
                if let url = URL(string: urlStr) ?? URL(string: urlStr, relativeTo: pageURL) {
                    // 避免重复添加
                    if !resources.contains(where: { $0.url.absoluteString == url.absoluteString }) {
                        let kind: AsyncResource.ResourceKind = URLFilter.isTextURL(url) ? .possibleText : .media
                        resources.append(AsyncResource(url: url, source: "jxkit_hook", kind: kind))
                    }
                }
            }
        }

        return resources
    }
}
