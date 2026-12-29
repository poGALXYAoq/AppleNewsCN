# 自定义翻译服务

[返回快速开始](README.md) · [English](#custom-providers)

使用 Apple 翻译可以跳过本页。若想用自己的模型，打开 **「译 → 翻译服务」**。

1. 选「OpenAI」，或选「OpenAI 兼容」并粘贴服务商提供的地址。
2. 填入密钥，点击「获取模型」选择模型，也可以直接输入模型 ID。
3. 点击「测试翻译」，确认例句能译成中文后，点「保存并返回」。

地址示例：DeepSeek `https://api.deepseek.com/v1`、OpenRouter `https://openrouter.ai/api/v1`、本机 Ollama `http://127.0.0.1:11434/v1`。本机服务可留空密钥；远端要求 HTTPS。密钥按地址保存在登录钥匙串。

无需选择协议。OpenAI 官方默认用 Responses，方便校验段落编号；其他新地址默认用兼容面更广的 Chat Completions，模型需能按要求输出 JSON。也可直接粘贴以 `/responses` 或 `/chat/completions` 结尾的完整地址。失败时不会自动改用另一接口重发。

## 调整译文

- **推理强度**：通常保留默认即可；想缩短等待可试「低」。
- **处理速度**：快速档可能额外收费，是否可用以账号权限为准。默认跟随服务商设置。
- **参考上下文**：附带标题、邻段和已有译文，帮助统一译名。

所有 API 模型都显示这两项。「跟随服务商」表示请求中不传对应参数；「关闭」则会明确发送 `none`。已知模型按能力表提供推理档位，其他模型提供通用选项，是否生效取决于接口。更换地址或模型时恢复默认。更改推理或上下文会使用独立缓存；只改速度仍可复用译文。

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

In **译 → 翻译服务**, choose OpenAI or **OpenAI 兼容** (compatible endpoint), enter the address if needed, then provide a key and model. Use **获取模型** to list models, **测试翻译** to test and **保存并返回** to save.

OpenAI defaults to Responses for structured output. Other new base URLs default to Chat Completions. Full URLs ending in `/chat/completions` or `/responses` are also accepted. Remote endpoints require HTTPS and a key. Loopback services such as `http://127.0.0.1:11434/v1` can use HTTP without a key. Keys are stored by address in the login Keychain.

All API models show reasoning effort and speed. **跟随服务商** omits the corresponding parameter. Unknown endpoints may reject or ignore manual overrides. Priority processing may cost extra.

Custom services may charge for translation and tests. The app never switches providers automatically. Reopening an article or manually resending unconfirmed requests may result in additional charges. See [Privacy](PRIVACY.md) for what is sent and stored.
