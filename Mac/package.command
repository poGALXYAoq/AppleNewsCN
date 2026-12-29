#!/bin/zsh
# Build a universal, ad-hoc signed DMG from a clean release tag.
set -euo pipefail
cd "${0:A:h:h}"
tag=${1:?Usage: ./Mac/package.command v1.4.0-beta.1}
[[ "$tag" =~ '^v[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$' ]] || exit 2
commit=$(git rev-parse --verify "refs/tags/$tag^{commit}")
echo "Source: $tag ($commit)"
mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
mkdir "$work/src" "$work/image"
git archive "$commit" | tar -xf - -C "$work/src"
app="$work/image/AppleNewsCN.app"
(
  cd "$work/src"
  native=$(CODE_SIGN_IDENTITY=- ./Mac/build.command)
  ditto --noextattr --norsrc "$native" "$app"
  source Mac/sources.zsh
  other=x86_64
  if [[ $(uname -m) == x86_64 ]]; then other=arm64; fi
  swiftc -target "$other-apple-macosx26.0" -swift-version 5 -D BUNDLE_APP -O \
    -module-name AppleNewsCN "${readerSources[@]}" main.swift -o "$work/other"
  lipo -create "$native/Contents/MacOS/AppleNewsCN" "$work/other" \
    -output "$app/Contents/MacOS/AppleNewsCN"
)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ ${tag%%-*} == "v$version" ]] || { echo 'Version mismatch'; exit 1; }
chmod -R a+rX "$app"
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --deep --strict --all-architectures "$app"
archs=$(lipo -archs "$app/Contents/MacOS/AppleNewsCN")
echo "Architectures: $archs"
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || exit 1
ln -s /Applications "$work/image/Applications"
file="AppleNewsCN-${tag#v}-universal.dmg"
hdiutil create -quiet -format UDZO -volname AppleNewsCN -fs HFS+ \
  -srcfolder "$work/image" "$work/$file"
hdiutil verify -quiet "$work/$file"
cd "$work"
shasum -a 256 "$file" > "$file.sha256"
echo "$work/$file"
