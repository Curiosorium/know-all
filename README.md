# Know-all · app

在 Mac 的仓库根目录使用两个独立入口。

- `bash preview.sh` 用 Safari 打开可交互的手机界面。点击「体验示例」查看同色异谱，输入幂等性或陷印试用本地示例。点击「消息弹窗」拖动滑条，关闭后点选中的词可重新打开。也可直接打开 app/index.html。
- `bash run.sh --glass` 编译并运行 Mac 菜单栏程序，在桌面显示免密钥试窗。移动或缩放窗口，拖动滑条观察灰度与释义变化。关闭后在菜单栏 know-all 选择「预览玻璃弹窗」。macOS 26 与 Xcode 26 工具链支持系统玻璃，较早版本使用 NSVisualEffectView 加高光。首次编译需要 Apple 命令行工具。
- 微信实测请从菜单栏打开 API 设置，授权辅助功能后选中文字按 ⇧⌘K。仅在可信服务上测试非敏感内容，选区及部分上下文会发送给提供方。模型可以通过 KNOW_ALL_MODEL 环境变量指定。

手机界面是浏览器原型。注册登录仅在当前页面演示，请用虚构信息。刷新会清除临时账号、历史和配置。体验示例会断开页面的 API 配置。填写自己的兼容 Chat Completions 的服务并确认后，页面发送测试请求，连接成功后停止输入 550 毫秒会自动提交文本。浏览器要求服务允许跨域，遇到限制请使用独立的 Mac 客户端。两个入口不共享密钥或历史。尚未提供原生 iOS 安装包。

# KNOW-ALL

央美大二价值创新与概念设计阶段作业

在 Mac 微信选中词或句子，按 ⇧⌘K。用日常中文读懂对方想表达什么。

## 当前版本：Mac 微信模型驱动原型

在项目目录运行 `bash run.sh`。启动后从菜单栏 KNOW-ALL 打开 API 设置，填写 OpenAI API Base URL（默认 `https://api.openai.com/v1`）和自己的 API Key。默认解释模型为 `gpt-6.2-sol`，可用 `KNOW_ALL_MODEL` 指定。Key 只保存在当前进程内，不写入仓库或磁盘，退出后需要重新填写。

- 在微信选中词或句子，按 ⇧⌘K；应用通过 macOS 辅助功能读取选区，并在微信窗口内显示非激活式浮窗。
- **词义 / 整句**由模型分别完成。运行时不查询本地词库；请求启用 JSON 输出约束。
- 点击「联网搜索」时，应用调用 OpenAI Responses API 的 `web_search` 工具，核实选区中的公共术语；再把搜索证据交给解释模型生成最终白话结果。搜索模型默认 `gpt-4.1-mini`，可用 `KNOW_ALL_SEARCH_MODEL` 指定。联网搜索会产生额外 API 费用。
- 请求日志只记录模型名、HTTP 状态和耗时，不记录聊天原文或 API Key。

[Mac 微信安装与使用指南](docs/macOS.md) · [开发计划与验收清单](DEVELOPMENT.md)

## 测试

在 Mac 上运行：

```bash
mkdir -p build
xcrun swiftc -swift-version 5 tests/mac/main.swift macos/Client.swift -o build/check
./build/check
```

GitHub Actions 会在 macOS runner 上编译客户端并运行同一组检查。真实微信选区、辅助功能权限、API Key、联网搜索仍需在用户自己的 Mac 上实测。

## 资料归档

- [解释规则](macos/Skill.md)
- [早期调研与提示词演进](docs/KNOW-ALL-Skill-Research.md)
- [V2 词库来源记录（归档，不参与运行）](docs/Glossary-Sources.md)
