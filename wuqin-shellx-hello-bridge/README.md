# SHELLX × Hello 融合菜单

单一 RootHide tweak，把 Hello 键盘侠的能力扩展到 SHELLX 菜单：

1. SHELLX 图片菜单中注册 Hello 6.8.0-8 的原生图片动作 1–4；图片继续由 SHELLX 调用 Hello 自己的 `processImage:`，不经过本插件中转。
2. 增加「Hello 截图」底部菜单项；按下后沿用已测试分支的 0ms 主队列异步交接，向 Darwin 通知 `cn.zqbb.hello.keyboard.ai.screenshot.notif` 发送一次请求。它不保证 Hello UI 一定打开。

包标识：`com.wuqin.shellxhellobridge`。升级目标是旧图片桥 `com.axs.shellxhellobridge`；控制元数据声明替换旧图片桥及分离启动器 `com.axs.shellxhellolauncher`。安装此合并包时，包管理器可能卸载上述旧包；本轮没有连接或操作手机。

## URL 调用（1.0.0-6 新增，待真机验收）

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

- 单 dylib、单注入过滤器，仅 SpringBoard；URL 支持只拦截自己的精确 root，其余调用原样交回原处理链。无 `dlopen`、不模拟图像或写偏好。
- 四个原生图片动作继续尊重 Hello `shouldRegister`，不改用户动作开关。
- 启动入口保留旧逻辑插件 ID `com.axs.shellxhellolauncher.open`，用于与已注册的分离启动器去重；Theos 包 ID 与 `tweakIdentifier` 使用 `com.wuqin.shellxhellobridge`。
- 启动入口仍使用旧通知，不等待 UI 完成，不重试；`0ms` 仅表示无固定等待，不代表整体零延迟。
- 锁定 SHELLX 11.3 / Hello 6.8.0-8 / iOS 16+。不同版本需重新验证混淆接口。

## 构建与验证

GitHub Actions 使用固定 RootHide Theos、iPhoneOS 16.5 SDK，分别构建 arm64 / arm64e，并验证包结构与 CodeDirectory 页哈希。离线核验不等于 CMS / iOS 信任判断，也不代表真机加载、菜单或 UI 验收。
