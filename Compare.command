#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p .build
swiftc -swift-version 5 AX.swift Terra.swift Tests/Compare.swift -o .build/compare
exec .build/compare "$@"
