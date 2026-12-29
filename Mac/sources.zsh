# Shared source manifest, excluding the app entry point so tests can supply one.
[[ $(uname -m) == arm64 ]] || { echo 'AppleNewsCN 仅支持 Apple Silicon，请使用原生 arm64 终端。' >&2; exit 1; }
readerSources=(
  AX.swift Terra.swift Engine.swift Article.swift Reader.swift
  Mac/Usage.swift Mac/Providers.swift Mac/Home.swift Mac/Settings.swift Mac/Coordinator.swift
)
