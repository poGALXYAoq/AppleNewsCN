#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
umask 077
mkdir -p .build Previews
stage=$(mktemp -d "$PWD/.build/Mac.XXXXXXXX")
app="$stage/AppleNewsCN.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AppIcon.iconset"
cp Mac/Info.plist "$app/Contents/Info.plist"
cp Mac/ModelCatalog.json Mac/ModelCatalog.LICENSE "$app/Contents/Resources/"
swift Mac/Icon.swift "$stage/AppIcon.iconset"
iconutil --convert icns "$stage/AppIcon.iconset" --output "$app/Contents/Resources/AppIcon.icns"
cp "$stage/AppIcon.iconset/icon_512x512@2x.png" Previews/AppleNewsCN.png
source Mac/sources.zsh
swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 5 -D BUNDLE_APP -O -module-name AppleNewsCN "${readerSources[@]}" main.swift -o "$app/Contents/MacOS/AppleNewsCN"
codesign --force -s "${CODE_SIGN_IDENTITY:--}" --timestamp=none --options runtime "$app"
codesign --verify --deep --strict "$app"
if [[ "${1:-}" == "--install" ]];then
  dest="$HOME/Applications/AppleNewsCN.app"
  support="$HOME/Library/Application Support/AppleNewsCN"
  mkdir -p "$HOME/Applications" "$support"
  [[ ! -L "$dest" && ! -L "$support" && -O "$support" ]] || { echo '安装路径异常，已停止。'; exit 1; }
  if [[ -e "$dest" ]];then
    [[ -O "$dest" && "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == local.applenewscn.reader ]] || { echo '已有其他同名应用，未覆盖。'; exit 1; }
    if pgrep -x AppleNewsCN >/dev/null; then echo '请先从菜单栏退出旧版。';exit 1; fi
    mv "$dest" "$stage/Previous.bundle-backup"
  fi
  if ! mv "$app" "$dest" || ! codesign --verify --deep --strict "$dest"; then
    if [[ -d "$dest" ]]; then mv "$dest" "$stage/Failed.app"; fi
    if [[ -d "$stage/Previous.bundle-backup" ]]; then mv "$stage/Previous.bundle-backup" "$dest"; fi
    echo '安装未完成，已回退。'
    exit 1
  fi
  echo "$dest"
  echo '打开 AppleNewsCN，在菜单栏「译」开始。重排阅读无需录屏权限。'
else
  echo "$app"
fi
