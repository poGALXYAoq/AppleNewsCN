#!/bin/zsh
set -eu
cd "${0:A:h}"
umask 077
mkdir -p .build
swiftc -swift-version 5 AX.swift Terra.swift Engine.swift Article.swift Reader.swift Mac/Providers.swift Mac/Home.swift main.swift -o .build/AppleNewsCN
exec .build/AppleNewsCN "$@"
