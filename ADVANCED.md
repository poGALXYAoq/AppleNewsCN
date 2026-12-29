# 自定义翻译服务

[返回快速开始](README.md) · [English](#custom-providers)

使用 Apple 翻译可以跳过本页。若想用自己的模型，打开 **「译 → 翻译服务」**。

1. 选择 OpenAI、DeepSeek、OpenRouter、Ollama 或自定义兼容服务。
2. 填入密钥，点击「获取模型」选择模型，也可以直接输入模型 ID。
3. 点击「测试翻译」，确认例句能译成中文后，点「保存并返回」。

| 接口 | 基础地址示例 | 模型要求 |
|---|---|---|
| Chat Completions | `http://127.0.0.1:11434/v1` | 支持 JSON 输出 |
| Responses | `https://api.openai.com/v1` | 支持结构化输出 |

地址填到 API 根路径即可，应用会追加 `/chat/completions` 或 `/responses`。远程服务要求 HTTPS，本机回环地址可以使用 HTTP 和空密钥。密钥按地址保存在 macOS 登录钥匙串，留空沿用已保存的密钥。

## 调整译文

- **提示词与术语**：分别设置单段和多段翻译偏好，支持 `{{from}}`、`{{to}}`。术语表每行一组 `原文 → 译文`。
- **请求设置**：调整上下文、单批段数、频率、超时和温度。关闭上下文后仍会发送待译原文、提示词与术语。
- **用量与缓存**：在「译 → 设置」查看用量。译文缓存保留 72 小时，合计上限 20 MiB。切换模型、提示词、术语、温度或上下文会使用独立缓存；只改限速、超时或批量仍可复用译文。

## 费用与重试

「译 → 设置 → 阅读排版 → 提前翻译」默认开启。优先翻译当前屏幕。短文（不超过 80 块、18,000 个 UTF-16 单元）继续译至文末；长文最多提前 32 块、6,400 个 UTF-16 单元。关闭后只处理本次阅读看到的段落。切到其他应用时暂停发新请求，回到 News 后继续。

自定义服务可能收费。测试会发送固定例句及当前翻译偏好。每次启动最多尝试 60 批阅读请求，手动测试另计。切换文章或模型后，已发出的请求仍可能完成并计费。应用不会自动切换服务。

连接失败或限流时最多自动重试两次。超时、断流或响应无法校验时，本次阅读会跳过相关段落。手动重发或重开文章会重新请求未确认的段落，可能重复计费。服务端返回 5xx 时暂停当前页请求，可手动切换服务。

## 从 1.1 迁移

退出应用后，在原项目目录运行以下命令。若安装在系统「应用程序」目录，请将 `~/Applications` 换成 `/Applications`。

```sh
open ~/Applications/AppleNewsCN.app --args --import-terra "$PWD/.env.local"
```

仅在对应地址没有钥匙串密钥时导入，原文件保留。请勿分享 `.env.local`。

## Custom providers

In **译 → 翻译服务**, choose a provider, enter a key and select a model with **获取模型** or enter its ID. Use **测试翻译** to test, then **保存并返回** to save.

Enter the base URL only. The app adds `/chat/completions` for JSON-capable chat models or `/responses` for models with structured output. Remote endpoints require HTTPS and a key. Loopback services such as `http://127.0.0.1:11434/v1` can use HTTP without a key. Keys are stored by base URL in the login Keychain.

Custom services may charge for translation and tests. The app never switches providers automatically. Reopening an article or manually resending unconfirmed requests may result in additional charges. See [Privacy](PRIVACY.md) for what is sent and stored.
