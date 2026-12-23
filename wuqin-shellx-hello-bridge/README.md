# SHELLX × Hello 融合菜单

单一 RootHide tweak，把 Hello 键盘侠的能力扩展到 SHELLX 菜单：

1. SHELLX 图片菜单中注册 Hello 的原生图片动作 1–4；图片继续由 SHELLX 调用 Hello 自己的 `processImage:`，不经过本插件中转。
2. 增加「Hello 截图」底部菜单项；按下后沿用已测试分支的 0ms 主队列异步交接，向 Darwin 通知 `cn.zqbb.hello.keyboard.ai.screenshot.notif` 发送一次请求。它不保证 Hello UI 一定打开。
3. 在 SHELLX「截图设置 → 调用指令」原生 action sheet 末尾、取消项之前添加 `Hello 截图：prefs://root=shellx_hello`；点击后按 SHELLX 原生语义复制 URL，不直接打开。

## 启动注册：每个宿主只执行一次

加载时仅向主队列异步提交一次注册，不设延迟补试，也不记录下一轮的进度。SpringBoard 独立安装菜单与 URL 适配，逐一检查四个原生图片动作和「Hello 截图」；Preferences 只初始化调用指令和名称适配。某个动作未授权或被拒绝，不影响其他可用动作。启动时缺少的原生动作或启动项不会在本次进程内由桥接定时补注册，即使稍后恢复授权或依赖就绪。

已有同 ID 的动作仍验证原生类、动作号和 `shouldRegister`，通过后保留，不重复注册。设置等模块按需响应 bundle 加载事件；这些事件不触发启动注册。用户点击截图、改名、图标更新和页面数据刷新保持原有行为，SHELLX 内置 `translate` 不处理。

## 截图菜单中的图标（待真机验收）

仅在初始栏和框选控制栏原生按钮绑定后检查四个 Hello 动作。按实际图片的透明度分布识别已知的「问答 / 图解 / 取字 / 翻译」小字位图，命中才用系统 `sparkles` 显示；不按功能名猜测。因此即使某内置动作实际返回同样的小字图，也会显示星光。正常系统图标、其他位图与 SHELLX 各栏自选图片 / SF 图标保持原样。没有可靠的行配置或匹配失败时不替换。不会改动原图文件、设置页图标或保存菜单配置。

## 动作名称刷新（实验性，仍待真机验证）

SpringBoard 仍由 SHELLX 11.3 原生 `SHELLXPluginManager syncPluginsToSettings` 生成插件元数据快照；原有 `SSAreaCaptureWindow reloadPluginsUI` 仍在菜单重建前同步，之后始终调用 SHELLX 原实现。

现在 Preferences 打开 SHELLX 插件列表或菜单排序页时，先用本地数据，再通过固定的 metadata-only Darwin 唤醒请求 SpringBoard 同步。底部初始菜单与框选控制菜单在转场开始前准备四项显示名，同步已建行，后续建行复用该页结果，不在每行读取文件。设置从后台返回时也先刷新当前可见的菜单。转场结束或重新激活后仍会复核；本地数据尚未更新、系统切换应用的静态预览不在首屏保证范围。SpringBoard 主线程按 ABI 守卫调用原生同步，并通知 Preferences 重新读取；请求合并、节流，页面重试次数有上限。通知不包含路径、偏好值、图片或 URL，也不打开截图 UI。若快照读取短暂失败，菜单排序页保留最后一次有效名称。

插件列表仍由原生 `reloadSpecifiers` 重建。菜单排序页和截图两栏仅按完整 ID 处理 action.1–4，优先读取 Hello `wantSnapperAction1..4`，以插件快照作为备用。仅覆盖显示文字，不改原生菜单、配置或动作执行。`V15-ALIAS-FIX.md` 描述的是历史版本 42。

- 在 SHELLX 保存新别名时，记录这一栏、这一项当时对应的 Hello 名称。检测到该项的 Hello 名称随后变化时，旧别名不再覆盖标题。切回原动作不会自动恢复旧别名；在 SHELLX 重新输入并确认同一别名（例如「翻译」），与设置新别名一样生效。仅打开、取消、排序或改图标不算改名。清除别名回到 Hello 名称。没有历史时会先保留已有别名，不能从两份静态配置推断安装前的先后。两栏各自保留原有别名，不互相复制。
- 仅在桥接自有的 `com.wuqin.shellxhellobridge.aliasanchor` 偏好域记录别名及比对所需的名称，最多两栏各四项。不按文件时间判断。切回设置、进入排序页以及下一次截图菜单重建时检查，非后台轮询。
- 底部初始菜单和框选控制菜单的「自定义 → 当前」以及「修改按钮名称」初始文本，按所点动作 ID 复用该页列表显示名。只在弹出时更新，取消不保存，不清除别名或图标；动作不明、重复或界面不匹配时保留原样。
- SHELLX 11.3 重建时关联同一窗口内的 `pluginForId:` 和插件按钮的原生点击绑定，不拼接两栏按下标猜测。接口不匹配时保留原生标题。跨进程偏好可见性与按钮行为需真机验收。

包标识：`com.wuqin.shellxhellobridge`。升级目标是旧图片桥 `com.axs.shellxhellobridge`；控制元数据声明替换旧图片桥及分离启动器 `com.axs.shellxhellolauncher`。安装此合并包时，包管理器可能卸载上述旧包；本地修改源码不代表已安装或验收修复版。

## URL 调用指令（待真机验收）

SHELLX「截图设置 → 调用指令」中新增一项：

```text
Hello 截图：prefs://root=shellx_hello
```

点击该项会按 SHELLX 原生行为复制 URL，并显示「已复制」提示；它本身不直接打开 URL。把复制结果粘贴到快捷指令的 URL 动作，并用「打开 URL」执行。

在快捷指令或支持打开 URL 的工具中使用：

```text
prefs://root=shellx_hello
```

- 不需要额外 helper App；本插件在 SpringBoard 的原生 URL 处理链中识别自己的地址，共用菜单的 Hello 请求函数、Pending 保护和 0ms 异步交接。
- 仅接受精确 root；方案名不区分大小写，也兼容 `prefs:root=shellx_hello`。不支持参数、路径、片段、重复 root 或编码别名；它们原样交给原处理链。
- `shellx_freeze`、`shellx_full`、`shellx_area` 及其他 URL 不由本插件处理，原始参数和返回结果保留。
- 不先打开 SHELLX；也不额外关闭已有画板、解锁屏幕或启动设置页。已有画板的交接和不同调用工具仍需真机确认。
- 方法不存在或类型签名不支持时不安装对应 hook；只在本宿主的一次启动注册中尝试，不设补试，也不堆叠 hook。
- 处理成功仅表示 URL 请求被接收；Hello 缺失、状态不满足或 UI 未出现时，不重发、不改授权、不绕过内部检查。

## 安全与行为边界

- 单 dylib，注入过滤器仅限 SpringBoard 与 `com.apple.Preferences`。设置扩展等待 ScreenshotShellPrefs 延迟加载后，只在原生 `SSAreaSettingsController/showURLSchemes` 作用域内追加一项；URL 路由仍仅在 SpringBoard 精确拦截自己的 root，其余调用原样交回原处理链。无 `dlopen`、不模拟图像或写偏好。
- 四个原生图片动作继续尊重 Hello `shouldRegister`，不改用户动作开关。
- 启动入口保留旧逻辑插件 ID `com.axs.shellxhellolauncher.open`，用于与已注册的分离启动器去重；Theos 包 ID 与 `tweakIdentifier` 使用 `com.wuqin.shellxhellobridge`。
- 启动入口仍使用旧通知，不等待 UI 完成，不重试；`0ms` 仅表示无固定等待，不代表整体零延迟。
- 安装仍要求 SHELLX（`com.iosdump.shellx`）、Hello 键盘侠（`cn.zqbb.hello.keyboard.ai`）和 iOS 16+，但不限制 SHELLX 或 Hello 的版本。原运行接口以 SHELLX 11.3 与 Hello 6.8.0-8 为基线；本地新增 Hello 6.8.0-12 的显式接口候选，不表示兼容所有版本，仍需编译和真机验收。

## Hello 6.8.0-12 接口适配（待构建与真机验收）

新版 Hello 的原生动作类与截图结构探针改名，取消安装版本限制不会自动适配运行接口。本修订仅增加明确的新旧候选：图片类 `TBPJTG` / `NYIBQT`，截图探针 `JRCTXM +UEPXOD:` / `TOOMZY +GHXOAG:`。每个候选仍按原方法类型检查；不扫描任意类、不混配类和方法，也不直接调用两个私有截图方法。

图片类在创建对象前选定；保留四个完整 ID、动作号和 ID 回读校验、原生 `shouldRegister`、注册后确认及去重。原生拒绝后不换类重试。已有任一受支持类的同 ID 对象通过检查后直接保留。截图仍仅发送原通知一次，不代表原生授权或 UI 已成功。菜单开关、别名、图标和其他生产模块不改，仍只有一次主队列启动注册。详见 `HELLO-68012-COMPAT.md`。

## 构建与验证

GitHub Actions 使用固定 RootHide Theos、iPhoneOS 16.5 SDK，只编译 arm64e（不含 arm64），并验证 dylib 为单架构、包结构与 CodeDirectory 页哈希。离线核验不等于 CMS / iOS 信任判断，也不代表真机加载、菜单或 UI 验收。
