import XCTest
@testable import Web2Markdown
import SwiftSoup
import Foundation

// MARK: - URLFilter 单元测试

final class URLFilterTests: XCTestCase {

    // MARK: 文本URL识别测试

    func testTextURLs() {
        // 已知文本类型应返回true
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/page.html")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/data.json")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/script.js")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/doc.md")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/file.txt")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/data.xml")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/style.css")!))
    }

    func testNonTextURLs() {
        // 已知非文本类型应返回false
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/image.jpg")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/photo.png")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/video.mp4")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/audio.mp3")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/doc.pdf")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/font.woff2")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/app.exe")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/archive.zip")!))
    }

    func testExtensionCaseInsensitive() {
        // 扩展名大小写不敏感
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/IMAGE.JPG")!))
        XCTAssertFalse(URLFilter.isTextURL(URL(string: "https://example.com/Video.MP4")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/PAGE.HTML")!))
    }

    func testNoExtensionDefaultText() {
        // 无扩展名默认视为文本（API端点）
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://api.example.com/v1/data")!))
        XCTAssertTrue(URLFilter.isTextURL(URL(string: "https://example.com/api/users")!))
    }

    // MARK: Content-Type文本判断测试

    func testTextContentTypes() {
        XCTAssertTrue(URLFilter.isTextContentType("text/html"))
        XCTAssertTrue(URLFilter.isTextContentType("text/plain; charset=utf-8"))
        XCTAssertTrue(URLFilter.isTextContentType("application/json"))
        XCTAssertTrue(URLFilter.isTextContentType("application/xml"))
        XCTAssertTrue(URLFilter.isTextContentType("application/javascript"))
        XCTAssertTrue(URLFilter.isTextContentType("application/ld+json"))
    }

    func testNonTextContentTypes() {
        XCTAssertFalse(URLFilter.isTextContentType("image/jpeg"))
        XCTAssertFalse(URLFilter.isTextContentType("video/mp4"))
        XCTAssertFalse(URLFilter.isTextContentType("audio/mpeg"))
        XCTAssertFalse(URLFilter.isTextContentType("application/octet-stream"))
        XCTAssertFalse(URLFilter.isTextContentType("application/pdf"))
        XCTAssertFalse(URLFilter.isTextContentType("font/woff2"))
    }

    func testNilContentTypeDefaultText() {
        // nil Content-Type默认视为文本
        XCTAssertTrue(URLFilter.isTextContentType(nil))
    }

    // MARK: 综合判断测试

    func testShouldDownloadAsText() {
        // 文本URL + 文本Content-Type = true
        XCTAssertTrue(URLFilter.shouldDownloadAsText(url: URL(string: "https://example.com/page.html")!, contentType: "text/html"))
        // 文本URL + 非文本Content-Type = false
        XCTAssertFalse(URLFilter.shouldDownloadAsText(url: URL(string: "https://example.com/data.json")!, contentType: "image/png"))
        // 非文本URL + 文本Content-Type = false
        XCTAssertFalse(URLFilter.shouldDownloadAsText(url: URL(string: "https://example.com/photo.jpg")!, contentType: "text/html"))
    }

    // MARK: Markdown链接生成测试

    func testMarkdownLinkForNonText() {
        let url = URL(string: "https://example.com/photo.jpg")!
        let link = URLFilter.markdownLinkIfNonText(url)
        XCTAssertEqual(link, "[photo.jpg](https://example.com/photo.jpg)")
    }

    func testNilMarkdownLinkForText() {
        let url = URL(string: "https://example.com/page.html")!
        let link = URLFilter.markdownLinkIfNonText(url)
        XCTAssertNil(link)
    }
}

// MARK: - HTMLCleaner 单元测试

final class HTMLCleanerTests: XCTestCase {

    func testRemoveScriptTags() throws {
        let html = "<html><body><p>Hello</p><script>alert('xss')</script><p>World</p></body></html>"
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertFalse(htmlOutput.contains("<script>"))
        XCTAssertTrue(htmlOutput.contains("Hello"))
        XCTAssertTrue(htmlOutput.contains("World"))
    }

    func testRemoveStyleTags() throws {
        let html = "<html><body><style>.red{color:red}</style><p>Content</p></body></html>"
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertFalse(htmlOutput.contains("<style>"))
        XCTAssertTrue(htmlOutput.contains("Content"))
    }

    func testRemoveAdElements() throws {
        let html = """
        <html><body>
        <div class="ad-banner">Buy this!</div>
        <div class="advertisement">Sponsored</div>
        <p>Real content</p>
        <aside>Sidebar</aside>
        </body></html>
        """
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertFalse(htmlOutput.contains("Buy this"))
        XCTAssertFalse(htmlOutput.contains("Sponsored"))
        XCTAssertTrue(htmlOutput.contains("Real content"))
    }

    func testRemoveHeaderFooter() throws {
        let html = """
        <html><body>
        <header><nav>Menu</nav></header>
        <main><p>Main content</p></main>
        <footer>Copyright</footer>
        </body></html>
        """
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertFalse(htmlOutput.contains("Menu"))
        XCTAssertFalse(htmlOutput.contains("Copyright"))
        XCTAssertTrue(htmlOutput.contains("Main content"))
    }

    func testFindContentRoot() throws {
        let html = """
        <html><body>
        <header>Nav</header>
        <article><p>Article content</p></article>
        <footer>Footer</footer>
        </body></html>
        """
        let doc = try HTMLCleaner.clean(html: html)
        let root = try HTMLCleaner.findContentRoot(in: doc)
        XCTAssertEqual(try root.tagNameNormal(), "article")
    }

    func testFindContentRootWithoutBody() throws {
        // 某些页面的HTML片段没有body标签（如Apple Developer文档，或GTM返回的template片段）
        let html = """
        <html>
        <head><title>Test</title></head>
        <main><p>Content without body</p></main>
        </html>
        """
        let doc = try HTMLCleaner.clean(html: html)
        // 不应抛出错误，应降级返回文档自身
        let root = try HTMLCleaner.findContentRoot(in: doc)
        // 应找到main标签
        XCTAssertEqual(try root.tagNameNormal(), "main")
    }

    func testFindContentRootFallbackToDocument() throws {
        // 完全没有html/body结构的HTML片段——SwiftSoup会自动创建body
        let html = "<p>Just content</p><h2>Title</h2>"
        let doc = try HTMLCleaner.clean(html: html)
        let root = try HTMLCleaner.findContentRoot(in: doc)
        // SwiftSoup为片段自动创建body标签
        XCTAssertFalse(try root.html().isEmpty)
    }

    func testRemoveEmptyElements() throws {
        let html = "<html><body><div></div><p>Content</p><span>  </span></body></html>"
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertTrue(htmlOutput.contains("Content"))
    }

    func testRemoveVideoAndAudio() throws {
        let html = "<html><body><video src='a.mp4'></video><p>Text</p><audio src='b.mp3'></audio></body></html>"
        let doc = try HTMLCleaner.clean(html: html)
        let body = try doc.body()!
        let htmlOutput = try body.html()
        XCTAssertFalse(htmlOutput.contains("<video"))
        XCTAssertFalse(htmlOutput.contains("<audio"))
        XCTAssertTrue(htmlOutput.contains("Text"))
    }
}

// MARK: - TableConverter 单元测试

final class TableConverterTests: XCTestCase {

    func testSimpleTable() throws {
        let html = """
        <table>
        <thead><tr><th>Name</th><th>Age</th></tr></thead>
        <tbody><tr><td>Alice</td><td>30</td></tr><tr><td>Bob</td><td>25</td></tr></tbody>
        </table>
        """
        let doc = try SwiftSoup.parse(html)
        let table = try doc.select("table").first()!
        let result = try TableConverter.convert(table: table)

        XCTAssertTrue(result.contains("| Name"))
        XCTAssertTrue(result.contains("| Age"))
        XCTAssertTrue(result.contains("| Alice"))
        XCTAssertTrue(result.contains("| Bob"))
        XCTAssertTrue(result.contains("---")) // 分隔线
    }

    func testTableWithoutThead() throws {
        let html = """
        <table>
        <tr><td>A</td><td>B</td></tr>
        <tr><td>1</td><td>2</td></tr>
        </table>
        """
        let doc = try SwiftSoup.parse(html)
        let table = try doc.select("table").first()!
        let result = try TableConverter.convert(table: table)
        // 兼容无thead/tbody的表格
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(result.contains("| A"))
        XCTAssertTrue(result.contains("| B"))
    }

    func testEmptyTable() throws {
        let html = "<table></table>"
        let doc = try SwiftSoup.parse(html)
        let table = try doc.select("table").first()!
        let result = try TableConverter.convert(table: table)
        XCTAssertEqual(result, "")
    }

    func testTableWithEmptyCells() throws {
        let html = """
        <table>
        <thead><tr><th>Col1</th><th>Col2</th></tr></thead>
        <tbody><tr><td>Data</td><td></td></tr></tbody>
        </table>
        """
        let doc = try SwiftSoup.parse(html)
        let table = try doc.select("table").first()!
        let result = try TableConverter.convert(table: table)
        // 空单元格应包含空格保持结构
        XCTAssertTrue(result.contains("| Data"))
    }

    func testTableWithChineseCharacters() throws {
        let html = """
        <table>
        <thead><tr><th>姓名</th><th>年龄</th></tr></thead>
        <tbody><tr><td>张三</td><td>28</td></tr></tbody>
        </table>
        """
        let doc = try SwiftSoup.parse(html)
        let table = try doc.select("table").first()!
        let result = try TableConverter.convert(table: table)
        XCTAssertTrue(result.contains("| 姓名"))
        XCTAssertTrue(result.contains("| 年龄"))
        XCTAssertTrue(result.contains("| 张三"))
    }
}

// MARK: - HTMLParser 单元测试

final class HTMLParserTests: XCTestCase {

    private let options = ConversionOptions(baseURL: URL(string: "https://example.com")!)

    private func parseAndConvert(_ html: String) throws -> String {
        let doc = try SwiftSoup.parse(html)
        guard let body = doc.body() else {
            throw NSError(domain: "test", code: 1)
        }
        return try HTMLParser.convert(element: body, options: options)
    }

    func testHeadings() throws {
        let html = "<h1>Title</h1><h2>Subtitle</h2><h3>Section</h3>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("# Title"))
        XCTAssertTrue(result.contains("## Subtitle"))
        XCTAssertTrue(result.contains("### Section"))
    }

    func testParagraph() throws {
        let html = "<p>Hello World</p>"
        let result = try parseAndConvert(html)
        XCTAssertEqual(result, "Hello World")
    }

    func testBoldAndItalic() throws {
        let html = "<p><strong>Bold</strong> and <em>Italic</em></p>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("**Bold**"))
        XCTAssertTrue(result.contains("*Italic*"))
    }

    func testLinks() throws {
        let html = "<p><a href='/page'>Click here</a></p>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("[Click here](https://example.com/page)"))
    }

    func testImages() throws {
        let html = "<img src='/photo.png' alt='My Photo'>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("![My Photo](https://example.com/photo.png)"))
    }

    func testImagesDisabled() throws {
        let noImageOptions = ConversionOptions(baseURL: URL(string: "https://example.com")!, keepImages: false)
        let doc = try SwiftSoup.parse("<img src='/photo.png' alt='Photo'>")
        let result = try HTMLParser.convert(element: doc.body()!, options: noImageOptions)
        XCTAssertFalse(result.contains("!["))
    }

    func testUnorderedList() throws {
        let html = """
        <ul>
        <li>Item 1</li>
        <li>Item 2</li>
        <li>Item 3</li>
        </ul>
        """
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("- Item 1"))
        XCTAssertTrue(result.contains("- Item 2"))
        XCTAssertTrue(result.contains("- Item 3"))
    }

    func testOrderedList() throws {
        let html = """
        <ol>
        <li>First</li>
        <li>Second</li>
        </ol>
        """
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("1. First"))
        XCTAssertTrue(result.contains("2. Second"))
    }

    func testBlockquote() throws {
        let html = "<blockquote><p>Quoted text</p></blockquote>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("> Quoted text"))
    }

    func testCodeBlock() throws {
        let html = "<pre><code class='language-swift'>let x = 1</code></pre>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("```swift"))
        XCTAssertTrue(result.contains("let x = 1"))
        XCTAssertTrue(result.contains("```"))
    }

    func testInlineCode() throws {
        let html = "<p>Use <code>print()</code> function</p>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("`print()`"))
    }

    func testHorizontalRule() throws {
        let html = "<p>Above</p><hr><p>Below</p>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("---"))
    }

    func testStrikethrough() throws {
        let html = "<p><del>Old text</del></p>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("~~Old text~~"))
    }

    func testAbsoluteURLPassthrough() throws {
        let html = "<a href='https://other.com/page'>External</a>"
        let result = try parseAndConvert(html)
        XCTAssertTrue(result.contains("[External](https://other.com/page)"))
    }

    func testMultipleBlocks() throws {
        let html = """
        <h1>Title</h1>
        <p>Paragraph one</p>
        <p>Paragraph two</p>
        <h2>Subtitle</h2>
        <p>More content</p>
        """
        let result = try parseAndConvert(html)
        // 块级元素之间应有空行
        let lines = result.components(separatedBy: "\n")
        XCTAssertTrue(lines.contains { $0.hasPrefix("# Title") })
        XCTAssertTrue(lines.contains { $0 == "Paragraph one" })
    }
}

// MARK: - AsyncContentExtractor 单元测试

final class AsyncContentExtractorTests: XCTestCase {

    func testExtractURLsFromInlineJS() {
        let jsCode = """
        fetch('https://api.example.com/data.json')
        var url = "https://example.com/page.html";
        """
        let urls = AsyncContentExtractor.extractURLsFromInlineJS(jsCode)
        XCTAssertTrue(urls.contains("https://api.example.com/data.json"))
        XCTAssertTrue(urls.contains("https://example.com/page.html"))
    }

    func testExtractExternalScriptURLs() throws {
        let html = """
        <html><head>
        <script src="https://cdn.example.com/lib.js"></script>
        <script src="/local/app.js"></script>
        </head></html>
        """
        let doc = try SwiftSoup.parse(html)
        let urls = try AsyncContentExtractor.extractExternalScriptURLs(from: doc)
        XCTAssertEqual(urls.count, 2)
    }

    func testNoScriptURLs() throws {
        let html = "<html><body><p>No scripts</p></body></html>"
        let doc = try SwiftSoup.parse(html)
        let urls = try AsyncContentExtractor.extractExternalScriptURLs(from: doc)
        XCTAssertEqual(urls.count, 0)
    }

    func testExtractAsyncResources() async throws {
        let html = """
        <html><body>
        <script>fetch('https://api.example.com/comments.json')</script>
        <p>Content</p>
        </body></html>
        """
        let doc = try SwiftSoup.parse(html)
        let pageURL = URL(string: "https://example.com")!
        let resources = try await AsyncContentExtractor.extractAsyncResources(from: doc, pageURL: pageURL)
        // 验证能提取到内联JS中的URL
        let hasAPIURL = resources.contains { $0.url.absoluteString.contains("api.example.com") }
        XCTAssertTrue(hasAPIURL)
    }
}

// MARK: - Models 单元测试

final class ModelsTests: XCTestCase {

    func testConversionOptionsDefaults() {
        let url = URL(string: "https://example.com")!
        let options = ConversionOptions(baseURL: url)
        XCTAssertTrue(options.keepImages)
        XCTAssertTrue(options.filterAds)
        XCTAssertTrue(options.includeAsyncContent)
        XCTAssertEqual(options.asyncContentTimeout, 10.0)
    }

    func testDownloadErrorDescriptions() {
        XCTAssertEqual(DownloadError.invalidURL.errorDescription, "URL无效")
        XCTAssertEqual(DownloadError.emptyContent.errorDescription, "下载内容为空")
        XCTAssertEqual(DownloadError.httpStatus(404).errorDescription, "HTTP错误: 404")
        XCTAssertTrue(DownloadError.nonTextContent(contentType: "image/png").errorDescription?.contains("image/png") ?? false)
    }

    func testConversionErrorDescriptions() {
        XCTAssertTrue(ConversionError.parseError("test").errorDescription?.contains("test") ?? false)
        XCTAssertEqual(ConversionError.downloadError(.emptyContent).errorDescription, "下载内容为空")
    }

    func testAsyncResourceKind() {
        let url = URL(string: "https://example.com/data.json")!
        let resource = AsyncResource(url: url, source: "script", kind: .possibleText)
        XCTAssertEqual(resource.source, "script")
        XCTAssertEqual(resource.kind, .possibleText)

        let mediaResource = AsyncResource(url: url, source: "img", kind: .media)
        XCTAssertEqual(mediaResource.kind, .media)
    }
}
