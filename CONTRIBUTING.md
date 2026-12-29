# 开发与验收

## 从源码安装 / Build from source

在 Apple Silicon Mac 上安装带 macOS 26 SDK 的 Xcode 或 Command Line Tools，双击 `Mac/Install.command` 即可编译、安装并启动。也可在项目目录运行：

On an Apple Silicon Mac with Xcode or Command Line Tools and the macOS 26 SDK, double-click `Mac/Install.command` or run:

```sh
./Mac/build.command --install
open ~/Applications/AppleNewsCN.app
```

升级前先退出旧版。默认使用临时签名；已有开发证书时可用 `CODE_SIGN_IDENTITY='Apple Development' ./Mac/build.command --install` 保持签名身份一致。若升级后系统显示已授权但应用不识别，请在系统设置中移除 AppleNewsCN 的旧记录，重新添加实际安装的版本。

## 提交前检查

使用 Apple Silicon Mac、macOS 26 或以上、带 macOS 26 SDK 的 Swift 工具链和 Python 3。常规 PR 请运行：

```sh
zsh Tests/check.zsh
./Mac/build.command
```

这两条命令不需要真实文章、API 密钥或系统授权。第一条会在回环地址随机端口启动模拟服务；第二条只在 `.build` 里构建签名应用。请勿在 CI 使用 `--install`、`--live` 或个人 News 账号。

## 手工验收

1. 使用测试账号或自己的 Mac 启动构建产物。首次启动应处于暂停状态。确认「翻译服务」默认选择系统翻译，测试例句可返回简体中文。
2. 检查辅助功能未授权时的入口；授权后先以无录屏权限运行，验证文本模式。录屏模式另测图片与段落对齐。
3. 在原生英文文章上快速滚动，检查标题、署名、图注、文末和已识别段落计数。切换文章、回到列表、切出 News，确认旧结果不会进入新文章。
4. 切换双语和纯中文，调节字号与行距。按 Esc 暂停，重新启动确认偏好恢复、翻译仍暂停。
5. 如涉及自定义接口，检查切换地址后不会复用其他地址的密钥，拒绝请求后可纠正配置，超时或错序时不会自动重发。

## 文件索引

- `main.swift`：应用入口、数据目录和进程锁。`Mac/Coordinator.swift` 负责生命周期、窗口跟随和阅读调度。
- `Mac/Home.swift`、`Mac/Settings.swift`：菜单栏、服务配置和设置中心。
- `Mac/Providers.swift`、`Mac/Usage.swift`：系统翻译、兼容 API、钥匙串及本机计数。
- `Mac/sources.zsh`：安装、开发和测试共享的源码文件列表。
- `AX.swift`、`Article.swift`、`Reader.swift`：文章识别、画面采集和渲染。
- `Engine.swift`：分批、上下文、缓存与防重复请求。`Terra.swift` 保留公共解码和旧实验工具。

测试样本请使用自编文本。不要提交原刊文章、私人截图、真实凭证、缓存或包含个人目录的日志。

## 模型能力表

`Mac/ModelCatalog.json` 从 [models.dev](https://github.com/anomalyco/models.dev) 提取，仅包含已核对服务地址下的 OpenAI 格式接口、推理档位和优先处理标识。来源版本与许可见 [ModelCatalog.LICENSE](Mac/ModelCatalog.LICENSE)。应用和常规构建均不在线拉取此数据。

维护者用 Python 3.11+ 执行 `python3 Tools/update_models.py <上游完整提交 SHA>`。检查能力表与许可差异，核对 [OpenAI 推理](https://developers.openai.com/api/docs/guides/reasoning/)、[快速模式](https://developers.openai.com/api/docs/guides/priority-processing/)及相关供应商的协议后运行 `zsh Tests/check.zsh`。不要按模型名称前缀猜测支持情况。
