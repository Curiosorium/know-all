# know-all
央美大二价值创新与概念设计阶段作业

Mac 微信选中词或句子按 ⇧⌘K。运行 `bash run.sh`，详见 [微信试点指南](docs/macOS.md)。

## 转译 Skill V2.5

- [调研与写作结果](docs/KNOW-ALL-Skill-Research.md) 记录设计依据与发布前的原稿。
- [当前共用提示词](macos/Skill.md) 在启动后首次请求时读取，编辑后重启生效。请保留项目目录结构。
- [请求与纠错逻辑](macos/Client.swift) 根据任务、知识背景和领域追加指令。自动模式优先解析 JSON，同时兼容旧标签。

- [本地词库](macos/Glossary.json) 支持四个领域的词义、别名和语境线索。启动时取消 API 设置也可以查询已收录的词。

[词库来源与维护](docs/Glossary-Sources.md) · 420 个义项，686 种写法。OP、CPA 和 gradient 有多个义项，无法确定时单独查词会列出候选。
