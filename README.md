# SHELLX → Hello 截图入口 0.1.5（RootHide 0ms／0.0秒防连点测试版）

## 用途

在 **SHELLX 11.3** 的原生插件管理器注册独立的 **「Hello 截图入口」**。
SHELLX 仍按 `removeSnapAfterProcessing=YES` 管理原生选区销毁。
本版把主动固定等待设为 **0ms**，仍经主队列异步调度，仅发送一次 Hello 6.8.0-8 自带的 Darwin 截图通知。
这不是点击回调内同步投递，也不保证下一帧触发或窗口销毁/动画已经结束。

0.1.1 的 350ms 版本已由用户确认能打开 Hello 自己的选区和工具栏。
0.1.5 相对 0.1.3 只把连续点击防抖从 1 秒取消时间阈值（0 秒），保留 Pending 保护、0ms 主队列异步交接及其余运行逻辑。
0.1.2、0.1.3 和本版时序均尚无用户实机验收；0ms 不代表整体零延迟，Hello 自身截图与动画耗时仍在。
防抖只限制短时间重复点击，不让首次点击额外等待；缩短后可能更频繁发送通知。Pending 仅覆盖通知排队/发送期间，不等待 Hello 界面关闭。
0ms 更可能遇到 SHELLX 销毁未完成的时序冲突，不保证比 150ms 稳定。
安装成功、菜单出现、日志中的 `notify_status=0` 均不能单独证明 UI 成功。
若 Hello 不出界面、出现 SHELLX 残留或重叠，请停止测试并由用户手动回退 0.1.1，勿循环注销。

## 使用

1. 仅用于 RootHide，iOS 16+，SHELLX 11.3 + Hello 键盘侠 6.8.0-8。
2. 若装过用户参考源码对应的 `com.xiaofeifei.shellxhellobridge`，须先移除；
   本包声明冲突，防止其按标题拦截本包和原来的四个 Hello 图片动作。
3. 使用包管理器手动安装 deb，按包管理器/注入环境要求完成一次生效操作。
   本工程没有 `postinst`/重载脚本，不会自行注销、重启或反复重载。
4. 在 SHELLX 插件列表查找 **「Hello 截图入口」**，需要时由用户手动启用到菜单。
   本插件不修改已有菜单勾选；原生注册流程可能同步插件发现元数据。
5. 在非敏感页面打开 SHELLX 菜单，点击本入口一次即可。
   若不出 Hello 界面，停止点击；不自动重试，也不要因此循环注销。

## 与旧包的关系

- 不替换 `com.axs.shellxhellobridge` 四个原生图片动作，可并存。
- 不处理 SHELLX 传入的图片，不使用剪贴板，不导出图片/文字。
- 不 hook 按钮、SpringBoard 启动方法或任何第三方方法；无全局标题匹配。
- 不调用 Hello 私有 presenter，不重建其窗口，不绕过其状态/授权/完整性检查。
- 构造阶段仅在主队列 0/2/5/12/30 秒有限尝试注册，不发送截图通知。
- 仅实际点击可触发；一次接受的点击只发送一次通知，并保留 Pending 防重复，不再设置时间防连点阈值。
- 不输出截图内容、授权信息或用户偏好。日志只记录注册结果和发送状态。

## 参考源码的使用范围

参考上传的 `ShellXHelloBridge-0.1.0-source.zip` 中“先关闭 SHELLX，
再延迟 350ms 触发 Hello”的交接思路。本包不使用该源码的 `plugin_ref`
扫描、标题/类名模糊识别或替换方法实现，避免误拦原有 Hello 图片动作。
这里依靠 SHELLX 自己已存在的无参插件动作与原生销毁顺序。
0ms 只是没有主动固定等待，仍有异步队列调度；不是对窗口已关闭的运行时确认。
取消时间阈值不是单次启动等待。

## 构建与验证范围

0.1.5 沿用已成功加载的 0.1.1 工具链：macOS/Xcode 链接器及真正 RootHide Theos scheme，强制构建 **arm64 + arm64e 两个真实切片**，最低 iOS 16.0。
相对 0.1.3，运行时代码严格仅把防抖比较阈值从 1.0 改为 0.0（取消时间限制）；0ms 异步交接、Pending 保护及其余运行源码不变。包版本、文档与验证条件同步更新。
0.1.1 的完整软件启动链路已获用户确认；各图片处理动作、长期稳定性和 0.1.2/0.1.3/0.1.5 的时序尚未验收。
0.1.0 曾未映射入当时 SpringBoard，尚无注入器拒载错误证明 CPU 架构是唯一原因。
包元数据 `Architecture: iphoneos-arm64e` 与 Mach-O CPU 切片分别核验，不改 subtype 冒充 arm64e。
使用 iPhoneOS16.5.sdk，SDK 仓库实际提交与 Xcode 版本记录在构建证据中。
RootHide Theos 固定提交为 `09a05c56b0d47aa2f1b2a9b56273fbaf6d9353c2`。

`sh build.sh`：只构建 RootHide，强制 `ARCHS="arm64 arm64e"`。
`python3 scripts/verify.py --source-only`：源码约束检查，非运行时测试。
`python3 scripts/verify.py --packages packages --slices dual --output verification.json`：
包结构、注入范围、两个实际 CPU 切片、RootHide install name、嵌入式 SHA-256 代码页核对。
macOS ldid 的 CodeDirectory flags 为 0，与旧四动作桥一致；检查器只核对代码页，不要求 CS_ADHOC 位，也不把 flags=0 称为 ad-hoc 或系统信任通过。
`python3 scripts/test_verify.py` 验证 flags=0/2 的有效代码页可核对、损坏代码/零长度摘要/截断签名均拒绝。
这些检查不验证 iOS 系统信任；新版的实际加载、菜单注册和 Hello UI 均尚未实机验证。

## 卸载

在包管理器移除 `com.axs.shellxhellolauncher`；不卸载 Hello、SHELLX 或四动作桥。
SHELLX 可能保留已发现插件的历史菜单配置，本包不会擅自清理用户偏好。
