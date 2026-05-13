# Web2Markdown

将网页 URL 的 HTML 内容转换为干净 Markdown 格式的 Swift 跨平台工具库。

## 项目简介

Web2Markdown 读取任意 URL 的 HTML 页面，通过 SwiftSoup 解析 DOM、清洗广告和导航等无关内容，将正文转换为规范的 Markdown 文档。同时通过 JXKit（JavaScriptCore）执行页面 JavaScript，捕获 AJAX/fetch 异步请求的 URL，下载文本内容也转换为 Markdown 拼接到末尾。

## 核心能力

| 功能 | 说明 |
|------|------|
| 🌐 HTML → Markdown | 标题、段落、链接、图片、列表、引用块、代码块、表格全支持 |
| 🧹 智能清洗 | 移除 script/style/广告/导航/空元素，自动定位正文容器 |
| 📊 表格转换 | HTML `<table>` → GFM 格式表格，中文对齐 |
| 🔄 异步内容 | JXKit 执行页面 JS 提取异步 URL，下载后拼接 |
| 🚫 非文本过滤 | 自动识别图片/视频/音频等，只保留 Markdown 链接 |
| ✅ AST 验证 | swift-markdown 解析 AST 验证和规范化输出 |
| 🖥️ 跨平台 | macOS 13+, iOS 16+, Linux |

## 项目结构

```
Web2Markdown/
├── Package.swift                    # Swift Package Manager 配置
├── Sources/
│   └── Web2Markdown/               # 核心库
│       ├── README.md               # 库模块说明文档
│       ├── Web2Markdown.swift      # 库入口，编排8步转换流程
│       ├── Models.swift            # 数据模型和错误类型
│       ├── HTMLDownloader.swift    # URL 下载 + Content-Type 过滤
│       ├── HTMLCleaner.swift       # HTML 清洗（去广告/导航/空元素）
│       ├── HTMLParser.swift        # DOM 遍历 → Markdown 核心转换
│       ├── TableConverter.swift    # HTML表格 → GFM Markdown表格
│       ├── AsyncContentExtractor.swift # JXKit JS 执行 + URL 提取
│       └── URLFilter.swift         # 文本/非文本资源 URL 过滤
├── web2md/                         # 命令行工具
│   ├── README.md                   # CLI 工具说明文档
│   └── web2md.swift               # 命令行入口
└── Tests/
    └── Web2MarkdownTests/
        └── Web2MarkdownTests.swift # 45个单元测试
```

## 快速开始

### 命令行使用

```bash
# 克隆项目
git clone <repo-url> && cd Web2Markdown

# 编译
swift build -c release

# 转换网页
.build/release/web2md https://example.com

# 保存到文件
.build/release/web2md https://example.com -o article.md
```

### 作为库使用

在 `Package.swift` 中添加依赖：

```swift
.package(url: "https://github.com/your-org/Web2Markdown.git", from: "1.0.0")
```

```swift
import Web2Markdown

let converter = Web2Markdown()
let result = try await converter.convert(url: URL(string: "https://example.com")!)
print(result.markdown)
```

## 模块说明

- **[Web2Markdown 库](Sources/Web2Markdown/README.md)** — 核心库，包含 HTML 下载、清洗、解析、异步内容提取、Markdown 生成等全部功能
- **[web2md CLI](web2md/README.md)** — 命令行工具，基于 ArgumentParser，支持多种选项

## 依赖

| 依赖 | 版本 | 用途 |
|------|------|------|
| [SwiftSoup](https://github.com/scinfu/SwiftSoup) | from 2.6.0 | HTML DOM 解析 |
| [swift-markdown](https://github.com/apple/swift-markdown) | from 0.8.0 | Markdown AST 处理 |
| [JXKit](https://github.com/jectivex/JXKit) | up to next major from 3.0.0 | JavaScript 引擎 |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) | from 1.7.1 | CLI 参数解析 |

## 转换流程

```
URL → 下载HTML → 清洗广告/导航 → 定位正文容器 → DOM遍历转Markdown
                                                    ↓
                               JXKit提取异步URL → 过滤非文本 → 下载文本 → 转Markdown
                                                    ↓
                               swift-markdown AST验证 → 合并异步内容 → 最终输出
```

## 测试

```bash
swift test
```

共 45 个单元测试覆盖所有模块：URLFilter、HTMLCleaner、TableConverter、HTMLParser、AsyncContentExtractor、Models。

## 许可证

开源项目，待定。
