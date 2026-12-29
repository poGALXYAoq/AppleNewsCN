# AppleNewsCN

[简体中文](README.md) · English · [Privacy](PRIVACY.md) · [MIT license](LICENSE)

A macOS menu bar reader for English articles in Apple News. Read English and Simplified Chinese together or show only the translation. The default Apple translation service works on device after the language packs are installed. No API key is required.

This is an independent project, not affiliated with Apple. You need access to Apple News and to the articles you read. The interface is currently in Simplified Chinese.

## Build and start

**[Download 1.4.0 Beta 1 for Apple Silicon (arm64 DMG)](https://github.com/poGALXYAoq/AppleNewsCN/releases/download/v1.4.0-beta.1/AppleNewsCN-1.4.0-beta.1-arm64.dmg)** · [Release notes and SHA-256](https://github.com/poGALXYAoq/AppleNewsCN/releases/tag/v1.4.0-beta.1) · [Source](https://github.com/poGALXYAoq/AppleNewsCN/archive/refs/tags/v1.4.0-beta.1.zip)

**Apple Silicon only (M1 or newer), macOS 26.0 or later.** Automated builds, checks and app launch tests run on macOS 26. Reading has been tested locally on macOS 27. We estimate macOS 26 compatibility can be maintained until autumn 2028, subject to changes in News and the SDK. This is a project estimate, not an Apple support commitment.

Open the DMG, drag AppleNewsCN to Applications, eject the disk image, and launch the app from Applications. No development tools are required. It is ad-hoc signed, not Developer ID signed or notarized. If macOS cannot verify the developer, check the download source and checksum, then follow [Apple's instructions](https://support.apple.com/guide/mac-help/mh40616/mac) for **System Settings → Privacy & Security → Open Anyway**. Quit older versions before replacing them and keep just one copy.

**Optional source build:** Use macOS 26 or later, with Xcode or Command Line Tools providing Swift and the macOS 26 SDK. Double-click `Mac/Install.command` to build, install and launch, or run the following in the source directory:

```sh
./Mac/build.command --install
open ~/Applications/AppleNewsCN.app
```

The app runs independently of the source tree. Quit a running copy before upgrading. Builds are signed locally and not notarized. With an existing developer certificate, use `CODE_SIGN_IDENTITY='Apple Development' ./Mac/build.command --install` to keep a consistent signing identity. If macOS stops recognizing an old permission, remove only the outdated AppleNewsCN entry and add the newly installed app.

1. Open **译** in the menu bar and grant Accessibility access. It is required to read the focused News article and follow the window.
2. Open an English article in News and choose **开始翻译** (Start). If needed, open **翻译服务** (Translation service) and choose **检查并准备语言包** to download the English and Simplified Chinese packs.
3. Choose **中英双语** (bilingual) or **纯中文** (Chinese only). **重排阅读** reflows both languages into one column without screen capture. **原刊版式** uses Screen Recording access to preserve original typography and illustrations. Without that permission, text is reflowed.
4. Use the back arrow to navigate or the window icon to reveal the native News toolbar. Esc pauses translation. Use **退出应用** to quit. The app starts paused and pauses on system sleep.

## Settings

**译 → 设置** opens four tabs: translation service, reading preferences, usage and cache, and diagnostics. Adjust font sizes, English typeface, line spacing and column width. Diagnostics check local prerequisites. Only an explicit service test sends the example sentence.

For a custom provider, select Chat Completions or Responses. Enter a base URL, for example `https://api.openai.com/v1` or `http://127.0.0.1:11434/v1`, and a model ID. The app appends `/chat/completions` or `/responses`. Remote endpoints require HTTPS and an API key; loopback endpoints may use HTTP without a key. Credentials are stored in the macOS login Keychain by base URL. Use **获取模型** to list models, **测试翻译** to test, and **保存并返回** to save. Chat models must produce JSON; Responses models must support structured output.

Custom services may charge for requests. The app never switches providers automatically. Switching models separates caches and outstanding requests. Already submitted requests can finish after leaving an article. Reopening retries missing blocks, including uncertain requests, which may result in additional charges. The app caps custom reading attempts at 60 batches per launch. Manual tests are separate.

Translations expire after 72 hours and share a 20 MiB disk budget. The usage panel reports local counts, not invoices. See [Privacy](PRIVACY.md) for storage and deletion details.

## Development

Run `zsh Tests/check.zsh` with Python 3 installed. The checks use synthetic content, a loopback HTTP server and simulated power notifications. No Apple News account or paid API is needed. `./Mac/build.command` builds without installing. See [CONTRIBUTING.md](CONTRIBUTING.md).

The reader follows one focused News window. Embedded web content, uncommon layouts and dynamic recommendations may not be recognized. Report reproducible issues with OS and app versions, layout, provider and steps; omit keys, article text and private screenshots.
