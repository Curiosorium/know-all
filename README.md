# KNOW-ALL

央美大二价值创新与概念设计阶段作业

在 Mac 微信选中词或句子，按 ⇧⌘K。用日常中文读懂对方想表达什么。

## 当前版本：Mac 微信模型驱动原型

在项目目录运行 `bash run.sh`。启动后从菜单栏 KNOW-ALL 打开 API 设置，填写 OpenAI API Base URL（默认 `https://api.openai.com/v1`）和自己的 API Key。默认解释模型为 `gpt-6.2-sol`，可用 `KNOW_ALL_MODEL` 指定。Key 只保存在当前进程内，不写入仓库或磁盘，退出后需要重新填写。

- 在微信选中词或句子，按 ⇧⌘K；应用通过 macOS 辅助功能读取选区，并在微信窗口内显示非激活式浮窗。
- **词义 / 整句**由模型分别完成。运行时不查询本地词库；请求启用 JSON 输出约束。
- 每次选区都会先调用 OpenAI Responses API 的 `web_search` 工具核实公开术语和事实，再把搜索结果交给解释模型生成最多两句话的白话结果。搜索模型默认 `gpt-6.2-sol`，可用 `KNOW_ALL_SEARCH_MODEL` 指定；每次新选区和重新核实都会产生额外搜索费用。
- 若没有找到可引用来源，程序仍允许模型仅按原文改写普通日常句子；涉及陌生术语或外部事实时，必须明确表示无法核实，不得猜测。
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
