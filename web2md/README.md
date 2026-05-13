# web2md 命令行工具

## 简介

`web2md` 是 Web2Markdown 库的命令行前端，将网页 URL 内容转换为 Markdown 文档。

## 安装

```bash
cd /path/to/Web2Markdown
swift build -c release
# 二进制文件在 .build/release/web2md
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

### 示例

```bash
# 转换页面，不保留图片
web2md https://example.com --no-images

# 转换页面，只获取静态HTML内容
web2md https://example.com --no-async

# 转换页面，30秒超时
web2md https://example.com --timeout 30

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

警告信息输出到 stderr，不污染 Markdown 内容。
