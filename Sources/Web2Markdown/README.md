# Web2Markdown 库模块

## 简介

Web2Markdown 是一个 Swift 库，将网页 URL 的 HTML 内容转换为干净的 Markdown 格式文档。支持 macOS / iOS / Linux，适合用于网页内容存档、AI 训练数据清洗、阅读模式等场景。

## 功能特性

- **HTML -> Markdown**：支持标题、段落、链接、图片、列表、引用块、代码块、表格等全部常见 HTML 元素
- **HTML 清洗**：自动移除 `<script>`、`<style>`、广告元素、导航栏、页脚等非正文内容
- **表格支持**：HTML `<table>` 转换为 GFM（GitHub Flavored Markdown）格式表格
- **异步内容提取**：通过 JXKit（JavaScriptCore）执行页面 JS，捕获 AJAX/fetch 请求的 URL，下载并拼接到 Markdown 末尾
- **非文本过滤**：自动识别并跳过图片、视频、音频等非文本资源，转为 Markdown 链接
- **AST 规范化**：使用 Apple swift-markdown 的 AST 解析验证和规范化输出
- **跨平台**：macOS 13+, iOS 16+, Linux（需安装 libjavascriptcoregtk）

## 架构

```
URL
  |
  v
HTMLDownloader --- URLSession 下载HTML，Content-Type过滤
  |
  v
HTMLCleaner --- SwiftSoup 清洗HTML（去script/style/广告/导航）
  |
  +--- AsyncContentExtractor --- JXKit 执行JS，提取异步URL
  |         |
  |         v
  |    URLFilter --- 区分文本/非文本资源
  |         |
  |         v
  |    HTMLDownloader --- 下载文本内容
  |         |
  |         v
  |    HTMLCleaner + HTMLParser --- 转Markdown
  |
  v
HTMLParser --- SwiftSoup DOM遍历 -> Markdown字符串
  |
  +-- TableConverter --- <table> -> GFM表格
  |
  v
Markdown.Document --- swift-markdown AST 验证+格式化
  |
  +-- 异步内容（--- 分隔线 + 来源链接）
  |
  v
最终 Markdown 文档
```

## 文件结构

```
Sources/Web2Markdown/
+-- Web2Markdown.swift          # 库对外入口，组装8步转换流程
+-- Models.swift                # 数据模型（AsyncResource, ConversionOptions, ConversionResult, 错误类型）
+-- HTMLDownloader.swift        # URL下载 + Content-Type过滤
+-- HTMLCleaner.swift           # 清洗HTML（去脚本/样式/广告/导航）
+-- HTMLParser.swift            # SwiftSoup HTML DOM -> Markdown 核心转换
+-- TableConverter.swift        # HTML <table> -> GFM Markdown表格
+-- AsyncContentExtractor.swift # JXKit 执行JS，捕获异步请求URL
+-- URLFilter.swift             # URL过滤（区分文本/非文本资源）
```

## 使用方法

### 基础用法

```swift
import Web2Markdown

let converter = Web2Markdown()
let url = URL(string: "https://example.com/article")!
let result = try await converter.convert(url: url)

print(result.title)      // 页面标题
print(result.markdown)   // Markdown内容
print(result.finalURL)   // 最终URL（含重定向）
```

### 自定义选项

```swift
let options = ConversionOptions(
    baseURL: url,
    keepImages: false,          // 不保留图片
    filterAds: true,            // 过滤广告
    includeAsyncContent: false, // 不提取异步内容
    asyncContentTimeout: 30.0   // 异步内容超时30秒
)

let result = try await converter.convert(url: url, options: options)
```

### 转换结果

```swift
public struct ConversionResult {
    public let markdown: String        // 生成的Markdown文档
    public let title: String           // 页面标题
    public let sourceURL: URL          // 原始URL
    public let finalURL: URL           // 最终URL（重定向后）
    public let asyncResources: [AsyncResource]  // 异步资源列表
    public let warnings: [String]      // 转换警告（不阻断流程）
}
```

## 依赖

| 依赖 | 用途 | 许可证 |
|------|------|--------|
| [SwiftSoup](https://github.com/scinfu/SwiftSoup) | HTML DOM 解析和操作 | MIT |
| [swift-markdown](https://github.com/apple/swift-markdown) | Markdown AST 解析和格式化 | Apache 2.0 |
| [JXKit](https://github.com/jectivex/JXKit) | JavaScript 引擎，执行页面 JS 提取异步 URL | LGPL-3.0 |

## 关键设计决策

### HTMLCleaner 清洗策略

1. 移除无用标签：`script`, `style`, `iframe`, `video`, `audio`, `canvas`, `svg` 等
2. 移除广告元素：通过 CSS 类名/ID 模式匹配（`*ad-*`, `*advertisement*`, `*sponsor*`, `*banner*` 等）
3. 移除结构元素：`header`, `footer`, `nav`, `.navbar`, `.menu` 等
4. 移除空元素：递归删除无文本且无子元素的容器
5. 正文定位：优先级 `article` > `main` > `[role=main]` > `body`

### HTMLParser 转换规则

| HTML元素 | Markdown输出 |
|---------|-------------|
| `<h1>` ~ `<h6>` | `#` ~ `######` ATX标题 |
| `<p>` | 段落（块间空行分隔） |
| `<a href="...">` | `[text](url)` |
| `<img src="..." alt="...">` | `![alt](url)` |
| `<ul><li>` | `- item` |
| `<ol><li>` | `1. item` |
| `<blockquote>` | `> quoted` |
| `<pre><code>` |  ```lang\ncode\n```  |
| `<strong>/<b>` | `**bold**` |
| `<em>/<i>` | `*italic*` |
| `<del>` | `~~strikethrough~~` |
| `<table>` | GFM表格（带对齐） |
| `<hr>` | `---` |
| `<br>` | 换行 |

### 异步内容处理

1. JXKit 注入钩子拦截 `fetch()` 和 `XMLHttpRequest.open()`
2. 执行页面内联 `<script>` 内容
3. 正则提取 JS 代码中的 URL 字面量
4. 收集 URL -> URLFilter 过滤 -> 下载文本内容 -> 转换为 Markdown
5. 追加到主体 Markdown 末尾，加 `---` 分隔线和来源说明

### 非文本过滤规则

| 类型 | 扩展名示例 |
|------|-----------|
| 图片 | jpg, png, gif, webp, svg, avif... |
| 视频 | mp4, webm, avi, mov, mkv... |
| 音频 | mp3, wav, ogg, flac, aac... |
| 文档 | pdf, doc, xls, ppt... |
| 压缩 | zip, tar, gz, rar... |
| 字体 | woff, woff2, ttf, otf... |

## 许可证

本模块是 [Web2Markdown](https://github.com/your-org/Web2Markdown) 项目的一部分，使用 **MIT 许可证**。
