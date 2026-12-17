# KNOW-ALL

央美大二价值创新与概念设计阶段作业

在 Mac 微信选中词或句子，按 ⇧⌘K。用日常中文读懂对方想表达什么。

## V3.1

在项目目录运行 `bash run.sh`，填写兼容 Chat Completions 的 API 地址和 Key。[微信试点指南](docs/macOS.md) 介绍权限、隐私、费用和测试方法。

- [解释规则](macos/Skill.md) 和[请求逻辑](macos/Client.swift) 让模型结合选区和可读的邻句回答。运行时不查询本地词库。
- [弹窗](macos/main.swift) 保留自动领域、手动切换、知识背景、点按词义与联网核实。
- [早期调研](docs/KNOW-ALL-Skill-Research.md) 与 [V2 词库资料](docs/Glossary-Sources.md) 供项目复盘。
