# 隐私说明 / Privacy

## 中文

- 辅助功能用于识别聚焦的 News 文章、获取段落和窗口位置、导航与跟随滚动。阅读层可见时监听 Esc 以暂停，不保存输入内容。
- 默认文字排版不采集画面。开启「原刊图文」并授权后，应用通过 ScreenCaptureKit 在本机采集 News 窗口；画面片段仅用于排版，不作为 API 输入，不写入译文缓存。
- 默认 Apple 翻译在本机处理，下载语言包可能需要联网。项目没有自建翻译服务器、广告或遥测上报。
- 选择自定义服务后，应用直接向配置的接口发送模型、内置翻译指令、目标文字及所选模型参数。默认提前翻译，短文可能分批发送全文，长文会发送当前屏幕以后的段落。可在「设置 → 阅读排版」关闭。启用上下文还会发送标题、邻段及部分前译。模型列表和翻译测试也会访问服务商。测试使用固定例句。服务商可能记录请求并收费。
- 密钥按地址存入用户登录钥匙串；在翻译服务页可单独删除。请勿把密钥写进地址。设置及累计用量保存在本机偏好设置中。旧版自定义提示词与术语不再发送。模型能力表随应用提供，不向 models.dev 发送请求。
- `~/Library/Application Support/AppleNewsCN/.local/news/` 包含明文中文译文和请求标记。译文自写入起保留 72 小时，合计最多 20 MiB；过期标记在维护时清理。清除译文不移除未决标记、在途结果或已显示内容。用量统计只保存计数，可单独重置。
- 完整移除：先在对应地址删除密钥，退出应用，移除应用包与上述 AppleNewsCN 数据目录，并清除 `local.applenewscn.reader` 偏好。旧版源码目录中的 `.env.local`、`.local/` 和私人截图由用户另行管理。

## English

Accessibility is used to inspect the focused News article, navigate it, and follow the window. Esc is monitored to pause reading; keystrokes are not recorded. Reflow mode does not request screenshots. Original layout mode uses local News window captures for rendering, never as API inputs or translation cache entries.

Apple translation runs on device; language downloads may require a connection. There is no project-operated translation server, advertising or analytics upload. With a custom provider, requests go directly to your configured endpoint and include the model, built-in instructions, selected options and source blocks. Read-ahead is on by default: short articles may be sent in full across batches, and longer articles include upcoming text. Turn it off in **设置 → 阅读排版 → 提前翻译**. Optional context adds the title, neighboring text and prior translation excerpts. Model discovery and test calls also contact the provider. Tests use a fixed sentence. Provider retention and charges may apply.

Keys are stored by address in the login Keychain. Settings and counters are ordinary local preferences; never put credentials in URLs. Legacy prompt and glossary overrides are no longer sent. The model catalog ships with the app; the app does not contact models.dev. Translation files under `~/Library/Application Support/AppleNewsCN/.local/news/` contain plaintext translations. The 72-hour / 20 MiB translation cache and aggregate usage counters can be cleared separately. Pending markers are kept until resolved or expired. In-flight responses can repopulate the cache.

To uninstall fully, remove each endpoint's key in settings, quit, remove the app and AppleNewsCN support directory, then remove preferences for `local.applenewscn.reader`. Legacy project-local `.env.local`, `.local/` and private screenshots are separate.
