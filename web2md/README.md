# web2md 命令行工具

## 简介

`web2md` 是 Web2Markdown 库的命令行前端，将网页 URL 内容转换为 Markdown 文档。

## 安装

### 从源码编译

```bash
git clone https://github.com/your-org/Web2Markdown.git
cd Web2Markdown
swift build -c release
# 二进制文件在 .build/release/web2md
```

### 使用 Swift Package Manager（开发中）

```bash
# 未来可通过 Homebrew 安装
brew install web2md
```

## 使用方法

### 基础用法

```bash
# 输出到标准输出
web2md https://example.com/article

# 保存到文件
web2md https://example.com/article --output article.md
web2md https://example.com/article -o article.md
```

### 命令行选项

| 选项 | 简写 | 说明 | 默认值 |
|------|------|------|--------|
| `--output <path>` | `-o` | 输出文件路径 | 输出到 stdout |
| `--no-images` | | 移除 Markdown 中的图片引用 | 保留图片 |
| `--no-async` | | 不提取页面异步加载的内容 | 提取异步内容 |
| `--no-filter` | | 不过滤广告和导航元素 | 过滤广告 |
| `--timeout <seconds>` | `-t` | 异步内容请求超时（秒） | 10.0 |
| `--debug` | | 输出转换过程详细信息到 stderr | 关闭 |

### 示例

```bash
# 转换页面，不保留图片
web2md https://example.com --no-images

# 转换页面，只获取静态HTML内容
web2md https://example.com --no-async

# 转换页面，30秒超时
web2md https://example.com --timeout 30

# 调试模式
web2md https://example.com --debug

# 组合使用
web2md https://example.com -o result.md --no-images --timeout 30
```

## 输出格式

输出的 Markdown 文档包含：

```markdown
# 页面标题

> 原文地址: https://example.com/article
> 包含 N 条异步加载的文本内容

正文内容...

---

> 异步内容来源: https://api.example.com/comments

异步加载的内容...
```

- 调试信息和警告输出到 stderr，不污染 Markdown 内容
- 多行文本使用代码块包裹
- JSON 内容使用代码块包裹并标注类型

## 输出示例

### 基本转换

```bash
$ web2md https://swift.org/blog
```

```markdown
# Swift 官方博客

> 原文地址: https://www.swift.org/blog/

## 最新文章

Swift 6.2 引入了新的并发模型...
```

### 调试模式

```bash
$ web2md https://example.com --debug 2>debug.log
```

查看 `debug.log` 获取转换过程的详细信息（下载耗时、清洗规则匹配、异步资源列表等）。

## 许可证

本工具是 [Web2Markdown](https://github.com/your-org/Web2Markdown) 项目的一部分，使用 **MIT 许可证**。
