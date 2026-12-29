#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
umask 077
mkdir -p .build Previews
swiftc AX.swift Terra.swift Engine.swift Article.swift Tests/ReaderChecks.swift -o .build/readerChecks
.build/readerChecks
swiftc AX.swift Article.swift Reader.swift Tests/Contrast.swift -o .build/contrast
.build/contrast
python3 Tests/save_check.py
swiftc -target "$(uname -m)-apple-macosx26.0" AX.swift Terra.swift Engine.swift Article.swift Mac/Providers.swift Tests/ProviderChecks.swift -o .build/providers
python3 Tests/providers.py
swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 5 -D BUNDLE_APP -typecheck \
  AX.swift Terra.swift Engine.swift Article.swift Reader.swift Mac/Providers.swift Mac/Home.swift main.swift
