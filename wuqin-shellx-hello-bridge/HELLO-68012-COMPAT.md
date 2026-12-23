# Hello 6.8.0-12：五项入口消失的本地兼容修订

## 故障与证据

只读设备检查确认 Hello `6.8.0-12`、SHELLX `11.3`、融合包 `1.0.0-53+depfix1` 均安装，三者的 dylib 均已加载到同一个 SpringBoard。Hello 更新后，旧注册代码查找的 `TBPJTG`、`JRCTXM` 不再出现在该实际安装二进制的 Objective-C 类元数据中；运行载荷未变的 depfix1 仅取消安装依赖锁定，不能解决接口变化。

实际安装版本的离线元数据列出：

| 用途 | 旧版候选 | 6.8.0-12 候选 |
|---|---|---|
| 原生四动作类 | `TBPJTG` | `NYIBQT` |
| 截图结构探针 | `JRCTXM +UEPXOD:` | `TOOMZY +GHXOAG:` |

`NYIBQT` 仍声明 `processImage:`（void/object）、`mySnapperAction_`（int）、`setMySnapperAction_:`（void/int）、`pluginIdentifier`（object）和 `shouldRegister`（BOOL）。`TOOMZY` 声明截图/选区相关属性及 `+GHXOAG:`（void/object，含 self/_cmd 共三个参数）。旧截图通知字符串也仍存在。这些是结构证据，不证明动作执行、授权结果或截图通知接收/UI成功。

## 改动边界

- 生产代码仅改 `Sources/WuqinShellXHelloBridge.m`；其他六个 Sources 文件、编译选项、薄 arm64e、RootHide 和注入过滤不变。
- 仅按两个已知类名选择结构兼容的图片候选，旧版优先；不扫描任意类。已注册的任一受支持类对象仍可保留，不重复创建。
- 类的选择发生在构造和 `shouldRegister` 之前；原生拒绝后不换类尝试。保留动作号、完整 ID 回读和注册后宿主集合校验。
- 截图探针严格配对旧/新类与 selector，仅检查、不调用。点击仍仅通过共享请求函数、Pending 合并和 0ms 主队列交接发送原 Darwin 通知一次。
- 不恢复启动重试，不清除菜单开关，不改别名、图标或用户配置，不处理 SHELLX 内置 `translate`，不改变原生授权。
- 依赖只按包名要求 Hello 与 SHELLX；这不是任意未来版本兼容承诺。

## 验证与未验证

本机可运行源码结构/静态回归、Settings 静态和生产 URL C 匹配器。真实注册与请求函数的 Foundation/Objective-C host fixture 需要 macOS；在 Alpine 显式跳过，不把 SKIP 当作运行成功。以实际 CI 日志及产物为编译/host 测试依据。

即使 host fixture 通过，仍需用户在新包安装后的新 SpringBoard 进程中确认：SHELLX 原生插件列表是否出现四项与截图项、按已有开关选择的菜单是否显示、图片动作由 Hello 正常处理、一次截图请求是否出现 Hello UI，以及名字/别名/图标与内置翻译是否保持原样。旧设置中部分动作原来可能被关闭；恢复注册不会擅自将其开启。

本次源码修订本身不包含安装、respring、重启、触发原生截图或改动设备配置。安装/验收不得由静态证据推定完成。
