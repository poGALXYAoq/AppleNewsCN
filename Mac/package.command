#!/bin/zsh
# Build an Apple Silicon, ad-hoc signed DMG from a clean release tag.
set -euo pipefail
cd "${0:A:h:h}"
[[ $(uname -m) == arm64 ]] || { echo 'Apple Silicon required'; exit 1; }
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
)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ ${tag%%-*} == "v$version" ]] || { echo 'Version mismatch'; exit 1; }
chmod -R a+rX "$app"
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --deep --strict --all-architectures "$app"
archs=$(lipo -archs "$app/Contents/MacOS/AppleNewsCN")
echo "Architectures: $archs"
[[ "$archs" == arm64 ]] || exit 1
ln -s /Applications "$work/image/Applications"
file="AppleNewsCN-${tag#v}-arm64.dmg"
hdiutil create -quiet -format UDZO -volname AppleNewsCN -fs HFS+ \
  -srcfolder "$work/image" "$work/$file"
hdiutil verify -quiet "$work/$file"
cd "$work"
shasum -a 256 "$file" > "$file.sha256"
echo "$work/$file"
