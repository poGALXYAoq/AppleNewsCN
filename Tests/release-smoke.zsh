#!/bin/zsh
# Only launch the packaged binary inside an isolated hosted runner.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]] || exit 2
cpu=$(uname -m)
echo "Host: $cpu, macOS $(sw_vers -productVersion), runner $RUNNER_ARCH"
[[ "$cpu:$RUNNER_ARCH" == arm64:ARM64 ]]
file=${1:A}
[[ $file == *-arm64.dmg ]]
(cd "${file:h}" && shasum -a 256 -c "${file:t}.sha256")
cd "$RUNNER_TEMP"
mkdir mounted
hdiutil attach -readonly -nobrowse -mountpoint "$PWD/mounted" "$file"
ditto mounted/AppleNewsCN.app AppleNewsCN.app
hdiutil detach "$PWD/mounted"
codesign --verify --deep --strict --all-architectures AppleNewsCN.app
binary="$PWD/AppleNewsCN.app/Contents/MacOS/AppleNewsCN"
[[ $(lipo -archs "$binary") == arm64 ]]
cat > smoke.swift <<'SWIFT'
import AppKit
import Translation
let process=Process()
process.executableURL=URL(fileURLWithPath:CommandLine.arguments[1])
try process.run()
defer {if process.isRunning {process.terminate()}}
try await Task.sleep(for:.seconds(5))
guard process.isRunning,let app=NSRunningApplication(processIdentifier:process.processIdentifier),
      app.isFinishedLaunching,app.bundleIdentifier=="local.applenewscn.reader",
      app.activationPolicy == .accessory else {fatalError("Menu bar app did not finish launching")}
print("PASS: packaged app finished launching as an accessory")
print("Apple News present:",NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.news") != nil)
let en=Locale.Language(identifier:"en"), zh=Locale.Language(identifier:"zh-Hans")
let state=await LanguageAvailability().status(from:en,to:zh)
print("English → Simplified Chinese:",state)
if state == .installed {
    let session=TranslationSession(installedSource:en,target:zh)
    let result=try await session.translate("The train arrived at the station.")
    print("On-device translation:",result.targetText)
    precondition(result.targetText.range(of:"[一-鿿]",options:.regularExpression) != nil)
} else {
    print("No installed language pair: skipping translation, not a translation pass.")
}
SWIFT
swift smoke.swift "$binary"
