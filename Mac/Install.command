#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
[[ $(uname -m) == arm64 ]] || { echo 'AppleNewsCN 需要 Apple Silicon 和原生 arm64 终端。'; exit 1; }
if (( ${$(sw_vers -productVersion)%%.*} < 26 )); then
  echo "AppleNewsCN 需要 macOS 26 或更新版本。"
  exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "请先运行 xcode-select --install 安装开发工具，再重新打开此安装器。"
  exit 1
fi
sdk=$(xcrun --sdk macosx --show-sdk-version)
if (( ${sdk%%.*} < 26 )); then
  echo "当前 SDK 为 $sdk，请更新 Xcode 或 Command Line Tools 至 macOS 26 SDK 或更新版本。"
  exit 1
fi
if pgrep -x AppleNewsCN >/dev/null; then
  echo "请先点菜单栏「译 → 退出应用」，然后重新打开此安装器。"
  exit 1
fi
echo "正在本机编译并安装 AppleNewsCN…"
./Mac/build.command --install
open "$HOME/Applications/AppleNewsCN.app"
