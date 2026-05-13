# Web2Markdown

将网页 URL 的 HTML 内容转换为干净 Markdown 格式的 Swift 跨平台工具库。

[![Swift](https://img.shields.io/badge/Swift-6.2+-F05138?logo=swift)](https://swift.org)
[![Platform](https://img.shields.io/badge/platform-macOS_iOS_Linux-blue)](#跨平台支持)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](CONTRIBUTING.md)

## 项目简介

Web2Markdown 读取任意 URL 的 HTML 页面，通过 SwiftSoup 解析 DOM、清洗广告和导航等无关内容，将正文转换为规范的 Markdown 文档。同时通过 JXKit（JavaScriptCore）执行页面 JavaScript，捕获 AJAX/fetch 异步请求的 URL，下载文本内容也转换为 Markdown 拼接到末尾。

### 适用场景

- 网页内容归档和长期保存
- AI 训练数据的网页内容清洗
- 阅读模式 / 无干扰阅读
- 文档站点批量抓取和转换
- 知识库构建

## 核心能力

| 功能 | 说明 |
|------|------|
| HTML -> Markdown | 标题、段落、链接、图片、列表、引用块、代码块、表格全支持 |
| 智能清洗 | 移除 script/style/广告/导航/空元素，自动定位正文容器 |
| 表格转换 | HTML `<table>` -> GFM 格式表格，中文对齐 |
| 异步内容 | JXKit 执行页面 JS 提取异步 URL，下载后拼接 |
| 非文本过滤 | 自动识别图片/视频/音频等，只保留 Markdown 链接 |
| AST 验证 | swift-markdown 解析 AST 验证和规范化输出 |
| 命令行工具 | 内置 CLI 工具，支持参数定制 |

## 项目结构

```
Web2Markdown/
├── Package.swift                    # Swift Package Manager 配置
├── LICENSE                          # MIT 许可证
├── CONTRIBUTING.md                  # 贡献指南
├── CODE_OF_CONDUCT.md               # 行为准则
├── .github/                         # GitHub 模板
│   ├── ISSUE_TEMPLATE/
│   └── PULL_REQUEST_TEMPLATE.md
├── Sources/
│   └── Web2Markdown/               # 核心库（详见下方模块说明）
│       ├── Web2Markdown.swift      # 库入口，编排 8 步转换流程
│       ├── Models.swift            # 数据模型和错误类型
│       ├── HTMLDownloader.swift    # URL 下载 + Content-Type 过滤
│       ├── HTMLCleaner.swift       # HTML 清洗
│       ├── HTMLParser.swift        # DOM -> Markdown 核心转换
│       ├── TableConverter.swift    # HTML 表格 -> GFM Markdown表格
│       ├── AsyncContentExtractor.swift # JXKit JS 执行 + URL 提取
│       └── URLFilter.swift         # 文本/非文本资源 URL 过滤
├── web2md/                         # 命令行工具
│   └── web2md.swift                # 命令行入口
└── Tests/
    └── Web2MarkdownTests/
        └── Web2MarkdownTests.swift # 45 个单元测试
```

## 快速开始

### 命令行使用

```bash
# 克隆并编译
git clone https://github.com/your-org/Web2Markdown.git
cd Web2Markdown
swift build -c release

# 转换网页
.build/release/web2md https://example.com

# 保存到文件
.build/release/web2md https://example.com -o article.md

# 不保留图片、不提取异步内容
.build/release/web2md https://example.com --no-images --no-async

# 调试模式（查看转换过程）
.build/release/web2md https://example.com --debug
```

CLI 完整选项请查看 [web2md 说明](web2md/README.md)。

### 作为库使用

在 `Package.swift` 中添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/your-org/Web2Markdown.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: ["Web2Markdown"]
    )
]
```

#### 基础用法

```swift
import Web2Markdown

let converter = Web2Markdown()
let url = URL(string: "https://example.com/article")!
let result = try await converter.convert(url: url)

print(result.title)       // 页面标题
print(result.markdown)     // Markdown 正文内容
print(result.finalURL)     // 最终 URL（处理重定向后）
```

#### 自定义配置

```swift
let options = ConversionOptions(
    baseURL: url,
    keepImages: false,            // 不保留图片，只保留链接
    filterAds: true,              // 过滤广告和导航元素
    includeAsyncContent: false,   // 不提取异步加载的内容
    asyncContentTimeout: 30.0     // 异步请求超时（秒）
)

let result = try await converter.convert(url: url, options: options)
print(result.markdown)
```

#### 处理转换结果

```swift
let result = try await converter.convert(url: url)

// 获取所有异步加载的资源
for resource in result.asyncResources {
    print("来源: \(resource.source), URL: \(resource.url)")
}

// 查看警告信息（非致命问题）
for warning in result.warnings {
    print("警告: \(warning)")
}
```

### Linux 环境说明

Linux 上需要安装 JavaScriptCore 系统库：

```bash
# Ubuntu / Debian
sudo apt-get install libjavascriptcoregtk-4.1-dev

# Fedora / CentOS
sudo dnf install webkitgtk4.1-jsc-devel

# Arch Linux
sudo pacman -S webkitgtk-6.0
```

## 依赖与许可证

### 项目许可证

Web2Markdown 使用 **MIT 许可证** - 详见 [LICENSE](LICENSE) 文件。

### 第三方依赖协议

| 依赖 | 版本 | 用途 | 许可证 | 协议说明 |
|------|------|------|--------|---------|
| [SwiftSoup](https://github.com/scinfu/SwiftSoup) | >= 2.6.0 | HTML DOM 解析 | [MIT](https://github.com/scinfu/SwiftSoup/blob/master/LICENSE) | 允许自由使用、修改、分发，需保留版权声明 |
| [swift-markdown](https://github.com/apple/swift-markdown) | >= 0.8.0 | Markdown AST 处理 | [Apache 2.0](https://github.com/apple/swift-markdown/blob/main/LICENSE.txt) | 允许商业使用，需包含许可证副本 |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) | >= 1.7.1 | CLI 参数解析（仅 CLI 工具使用） | [Apache 2.0](https://github.com/apple/swift-argument-parser/blob/main/LICENSE.txt) | 允许商业使用，需包含许可证副本 |
| [JXKit](https://github.com/jectivex/JXKit) | ~ 3.0.0 | JavaScript 引擎（提取异步 URL） | [LGPL-3.0](https://github.com/jectivex/JXKit/blob/main/LICENSE.LGPL) | 动态链接可商用，修改需开源修改部分 |

> 各依赖的许可证原文可在其 GitHub 仓库中找到。Web2Markdown 本身使用 MIT 许可证，不对第三方依赖的许可证义务负责，使用者需自行遵守。

## 转换流程

```
URL
  |
  v
HTMLDownloader  -- URLSession 下载 HTML，Content-Type 过滤
  |
  v
AsyncContentExtractor (预处理)  -- JXKit 注入钩子拦截 fetch/XHR
  |    |                             执行内联 JS，提取异步 URL
  |    v
  |  URLFilter  -- 区分文本/非文本资源
  |    |
  |    v
  |  HTMLDownloader  -- 下载文本内容
  |
  v
HTMLCleaner  -- SwiftSoup 清洗（去 script/style/广告/导航/空元素）
  |
  v
HTMLParser  -- DOM 遍历 -> Markdown（含 TableConverter 表格转换）
  |
  v
swift-markdown AST -- 验证 + 格式化
  |
  v
buildDocument -- 组装标题、正文、异步内容、来源信息
  |
  v
最终 Markdown 文档
```

### 三步回退机制

当正文提取为空时，自动依次尝试：

1. **DocC JSON 端点** — 检测 `/data/documentation/...json` 结构（适用 Apple DocC 站点）
2. **llms.txt** — 查找 `<link rel="llms">` 或 `/llms.txt`（AI 友好标准）
3. **Alternate Markdown** — 查找 `<link rel="alternate" type="text/markdown">`

## 跨平台支持

| 平台 | 状态 | 系统要求 |
|------|------|---------|
| macOS | 完全支持 | macOS 13+ (Ventura) |
| iOS | 完全支持 | iOS 16+ |
| Linux | 支持（需系统库） | Ubuntu 22.04+, Fedora 等（需安装 libjavascriptcoregtk） |
| Windows | 实验性 | 需安装 JavaScriptCore |

## 测试

```bash
# 运行所有测试
swift test

# 运行特定测试类
swift test --filter URLFilterTests

# 启用详细输出
swift test -v
```

共 45 个单元测试覆盖以下模块：

- **URLFilter** — 9 个测试（文本/非文本识别、Content-Type 判断）
- **HTMLCleaner** — 10 个测试（脚本移除、广告过滤、内容根定位）
- **TableConverter** — 5 个测试（表格转换、中文对齐）
- **HTMLParser** — 15 个测试（全部 HTML 元素转换）
- **AsyncContentExtractor** — 4 个测试（URL 提取）
- **Models** — 4 个测试（数据模型、错误类型）

## 贡献

欢迎贡献！请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 和 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

### 贡献方向

- 新增 HTML 元素转换支持
- 优化广告识别规则
- 提升跨平台兼容性
- 完善测试覆盖率
- 文档和用例

## 许可证

Web2Markdown 使用 **MIT 许可证**，详见 [LICENSE](LICENSE) 文件。

Copyright (c) 2025 Web2Markdown Contributors
