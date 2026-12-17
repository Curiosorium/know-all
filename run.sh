#!/bin/bash
set -eu
cd "$(dirname "$0")"
echo "[1/3] 检查 Mac 开发工具"
if ! xcrun --find swiftc >/dev/null; then
  echo "请检查 Swift。若未安装 Apple 开发工具，请运行 xcode-select --install" >&2
  exit 1
fi
test -s macos/Skill.md || { echo "缺少 macos/Skill.md，请使用完整项目启动。"; exit 1; }
test -s macos/Glossary.json || { echo "缺少 macos/Glossary.json"; exit 1; }
mkdir -p build
echo "[2/3] 编译 Swift，首次编译可能需要一些时间"
xcrun swiftc -O -swift-version 5 macos/main.swift macos/Client.swift -o build/KnowAll
echo "[3/3] 启动 KNOW-ALL Skill V2.5。请查看屏幕顶部菜单栏 KNOW-ALL → API 设置。运行期间终端会保持占用。"
exec ./build/KnowAll
