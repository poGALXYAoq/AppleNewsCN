# AppleNewsCN

打开用户应用程序文件夹里的 **AppleNewsCN.app**，也可以用 Spotlight 搜索 AppleNewsCN。在 Apple News 打开英文文章，点控制台的「开始翻译」。安装版每次冷启动都先暂停，正常使用无需终端。双击正在运行的应用可以唤回控制台。

- 顶部切换双语和纯中文，滚动阅读即可继续加载。数字表示已有译文的文本块数，包括图注与标题。省略号表示该段尚未就绪。
- 用 News 原生工具栏或侧栏切换文章。翻译层在列表、其他应用和暂停时隐藏。菜单栏「译」可暂停、继续或退出，阅读层右上角关闭或按 Esc 也可退出。
- 暂停、失焦和切换后不再发起先前文章的新请求。已发送的请求可能完成并记费，结果只写入原文缓存。用完请退出。
- 首次运行需为 AppleNewsCN 开启辅助功能（部分系统显示为「设备控制和数据访问」）。「录屏与系统录音」为可选原刊模式。没有录屏权限时仅使用文本近似版式。程序不修改任何系统权限。已在本机深色模式、英文 Apple News 原生文章上测试。

## 1.0.2 翻译策略

连续短块合批翻译、逐块显示。每批最多 8 块、3200 个 UTF-16 单元，前后最多附 1800 和 1500 字符、前译末尾及已译标题参考。只发一个在途请求。新版缓存独立，旧文重读可能重新计费。详见 [同文实测和成本](QUALITY.md)。

## 数据与费用

正常入口使用 GPT-6.1 Terra。按阅读位置发送当前文章的少量英文段落、刊物和文章开头、邻段节选及上一段译文。图片和屏幕内容仅在本机处理。架构及实测见 [REPORT.md](REPORT.md)。使用 API 可能产生费用，每次启动最多尝试 60 批。程序不会修改平台密钥额度。

.env.local 保存本机私密配置，请勿分享。.local/news 为按文章指纹隔离的中文译文缓存，.local/terra 是早期 TIME 对照实验缓存。所有缓存和截图均应留在本机。网络结果不确定时保留 .pending 防止自动重扣；核对账单后才应手动处理对应锁。保留已完成缓存可避免重复计费。

## 构建和检查

- `swiftc AX.swift Terra.swift Engine.swift Article.swift Tests/ReaderChecks.swift -o .build/readerChecks && .build/readerChecks` 为合成数据离线检查。
- [TRANSLATION.md](TRANSLATION.md) 记载此前只针对 TIME 的对照实验，不代表当前通用阅读层的调度。Compare.command、TerraSample.command 为实验工具。日常请用安装版。旧 run.command 保留用于开发，它在启动后直接开启翻译。

## 安装与本地构建

安装位置为 `~/Applications/AppleNewsCN.app`。项目目录由 `~/Library/Application Support/AppleNewsCN/workspace` 的私有路径文件指定。安装版仍需原项目所在目录来访问 .env.local 和 .local，请勿删除或共享。应用包只含可执行文件、图标、Info.plist 和本地签名。

需本机 Swift 开发工具及 macOS 26 或更高版本。运行 `./Mac/build.command` 在 .build 中构建独立应用包。先退出旧应用，再执行 `./Mac/build.command --install` 安装到用户目录。安装器拒绝覆盖其他标识符的同名应用。构建使用本机临时签名，未公证，不用于分发。重新编译后系统可能要求重新授权；如果系统显示已开启但控制台未识别，请在系统设置中只移除 AppleNewsCN 的旧记录，再用「＋」选择当前用户应用程序中的新版本。

[首次打开](Previews/Welcome.png) · [已授权控制台](Previews/Authorized.png) · [应用图标](Previews/AppleNewsCN.png)
