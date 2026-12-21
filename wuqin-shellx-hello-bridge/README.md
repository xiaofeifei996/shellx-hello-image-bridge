# SHELLX × Hello 融合菜单

单一 RootHide tweak，把 Hello 键盘侠的能力扩展到 SHELLX 菜单：

1. SHELLX 图片菜单中注册 Hello 6.8.0-8 的原生图片动作 1–4；图片继续由 SHELLX 调用 Hello 自己的 `processImage:`，不经过本插件中转。
2. 增加「Hello 截图」底部菜单项；按下后沿用已测试分支的 0ms 主队列异步交接，向 Darwin 通知 `cn.zqbb.hello.keyboard.ai.screenshot.notif` 发送一次请求。它不保证 Hello UI 一定打开。
3. 在 SHELLX「截图设置 → 调用指令」原生 action sheet 末尾、取消项之前添加 `Hello 截图：prefs://root=shellx_hello`；点击后按 SHELLX 原生语义复制 URL，不直接打开。

## 动作名称刷新（实验性，仍待真机验证）

SpringBoard 仍由 SHELLX 11.3 原生 `SHELLXPluginManager syncPluginsToSettings` 生成插件元数据快照；原有 `SSAreaCaptureWindow reloadPluginsUI` 仍在菜单重建前同步，之后始终调用 SHELLX 原实现。

现在 Preferences 打开 SHELLX 插件列表或菜单排序页时，会先呈现本地已有快照，再通过固定的 metadata-only Darwin 唤醒请求 SpringBoard 同步。SpringBoard 主线程按 ABI 守卫调用原生同步，并通知 Preferences 重新读取；请求合并、节流，页面重试次数有上限。通知不包含路径、偏好值、图片或 URL，也不打开截图 UI。若快照读取短暂失败，菜单排序页保留最后一次有效名称。

插件列表使用 SHELLX 的原生 `reloadSpecifiers` 重建；排序页只覆盖没有 `customName` 的 Hello 动作 2 显示标签。动作 3「取字」和动作 4「翻译」按用户要求保持原样，即使当前 item 未携带 `customName`；其他顺序、选择状态和偏好也不改。仍需真机验证 RootHide 跨进程快照可见性、私有控制器 hook、原生列表重读以及改名 getter 的运行时行为；本地编译/host fixture 不代表设备 UI 已验收。

包标识：`com.wuqin.shellxhellobridge`。升级目标是旧图片桥 `com.axs.shellxhellobridge`；控制元数据声明替换旧图片桥及分离启动器 `com.axs.shellxhellolauncher`。安装此合并包时，包管理器可能卸载上述旧包；本轮没有连接或操作手机。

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
- 方法不存在或类型签名不支持时不安装对应 hook；最多沿用五次启动时机尝试，不堆叠 hook。
- 处理成功仅表示 URL 请求被接收；Hello 缺失、状态不满足或 UI 未出现时，不重发、不改授权、不绕过内部检查。

## 安全与行为边界

- 单 dylib，注入过滤器仅限 SpringBoard 与 `com.apple.Preferences`。设置扩展等待 ScreenshotShellPrefs 延迟加载后，只在原生 `SSAreaSettingsController/showURLSchemes` 作用域内追加一项；URL 路由仍仅在 SpringBoard 精确拦截自己的 root，其余调用原样交回原处理链。无 `dlopen`、不模拟图像或写偏好。
- 四个原生图片动作继续尊重 Hello `shouldRegister`，不改用户动作开关。
- 启动入口保留旧逻辑插件 ID `com.axs.shellxhellolauncher.open`，用于与已注册的分离启动器去重；Theos 包 ID 与 `tweakIdentifier` 使用 `com.wuqin.shellxhellobridge`。
- 启动入口仍使用旧通知，不等待 UI 完成，不重试；`0ms` 仅表示无固定等待，不代表整体零延迟。
- 锁定 SHELLX 11.3 / Hello 6.8.0-8 / iOS 16+。不同版本需重新验证混淆接口。

## 构建与验证

GitHub Actions 使用固定 RootHide Theos、iPhoneOS 16.5 SDK，分别构建 arm64 / arm64e，并验证包结构与 CodeDirectory 页哈希。离线核验不等于 CMS / iOS 信任判断，也不代表真机加载、菜单或 UI 验收。

## 统一名称规则（1.0.0-15 基线改造）

四个 Hello 动作（1～4）走同一条规则，没有任何按动作区分：显示 Hello 当前名称，除非你在 SHELLX 里保存的自定义名比 Hello 的动作改名更晚。判定只读比较两个原生文件：

- `com.iosdump.screenshotshell.plist`（你在 SHELLX 保存的 `customName`）
- `cn.zqbb.HelloKbAI.plist`（Hello 的动作名称）

SHELLX 那份晚于 Hello 1 秒以上就以 SHELLX 为准，否则以 Hello 为准；Hello 名称被删时回退到该动作原来的显示名。只做只读比对与 `titleLabel.text` 替换，不写偏好、不清别名、不改启用状态、图标、顺序与选择状态。
