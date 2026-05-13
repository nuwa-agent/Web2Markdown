# 贡献指南

感谢你考虑为 Web2Markdown 做出贡献！本文档提供了项目贡献的规范和流程。

## 行为准则

本项目采用 [Contributor Covenant v2.1](CODE_OF_CONDUCT.md) 行为准则。请阅读并遵守，参与本项目即表示你同意遵守该准则。

## 如何贡献

### 报告 Bug

1. 先搜索 [Issues](https://github.com/your-org/Web2Markdown/issues) 确认是否已被报告
2. 使用 **Bug Report** 模板创建 Issue
3. 提供完整的复现步骤、运行环境（macOS/Linux/Windows, Swift 版本等）
4. 附上相关代码片段、错误日志或截图

### 提交新功能

1. 先创建 **Feature Request** Issue 讨论功能设计
2. 维护者确认方向后再开始编码
3. 提交 PR 时关联对应 Issue

### 提交 Pull Request

1. **Fork 本仓库** 并创建你的特性分支

   ```bash
   git checkout -b feat/my-feature
   ```

2. **代码风格**

   - 保持项目现有的代码风格和命名规范
   - 每个方法使用中文注释标明用途
   - 复杂逻辑添加行注释解释思路

3. **确保编译通过**

   ```bash
   swift build
   ```

4. **通过所有测试**

   ```bash
   swift test
   ```

5. **提交 PR**

   - 使用 **Pull Request** 模板
   - PR 标题遵循 `feat:` / `fix:` / `docs:` / `chore:` 前缀
   - 关联相关 Issue

### 开发环境要求

- Swift 6.2+
- macOS 13+ / Linux（需安装 libjavascriptcoregtk）
- Xcode 16+（可选，macOS 开发）

### 项目结构

```
Sources/Web2Markdown/    # 核心库
web2md/                  # 命令行工具
Tests/                   # 测试
```

## 发布流程

1. 更新 `CHANGELOG.md`
2. 创建 Git Tag（遵循语义化版本）
3. 维护者发布 Release

## 提问

如有疑问，请通过 GitHub Issues 提问，维护者会在 48 小时内回复。
