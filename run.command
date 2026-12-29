#!/bin/zsh
set -eu
cd "${0:A:h}"
umask 077
mkdir -p .build
source Mac/sources.zsh
swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 5 "${readerSources[@]}" main.swift -o .build/AppleNewsCN
exec .build/AppleNewsCN "$@"
