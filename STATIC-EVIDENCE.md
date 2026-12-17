# 静态证据与限制

目标：用户提供的 Hello 6.8.0-8 / SHELLX 11.3，第一 arm64 slice；下列地址均未加 ASLR slide。

## Hello 原生注册代码的动作基数

函数范围 `0x1d15b4..0x1d2564`，未对混淆函数完整还原为源代码，但确认了以下局部数据流：

- `0x1d15cc` 建立 FP；`0x1d15d0` 再分配 `0x490` 栈空间，因此 FP = 当前 SP + `0x4e0`。
- `0x1d15e0`：x22 = 当前 SP + `0x98`。
- `0x1d1b08` 把初始枚举索引槽 `[x22+0x378]` 置零；`0x1d2230..34` 将该索引读出并存入 `[x22+0x368]`，随后用它调用 `objectAtIndexedSubscript:`；原生代码还通过 `intValue > 0` 筛选配置项。
- `0x1d1d9c..a4`：读取索引、加 1、写入 `[x22+0x380]`。
- `0x1d2464`：setter 的 w2 参数来自 `[FP-0xc8]`。两地址相等：`0x4e0-0xc8 = 0x98+0x380 = 0x418`，即传入“索引+1”，并非零基枚举值。
- `0x1d1a94..9c` 从 `0x65faa8` 加载 `setMySnapperAction_:`，保存到 `[x22+0x3a0]`；`0x1d2468..70` 使用这一 selector 调用 setter。
- `0x1d1d54..5c` 的 classref `0x660918` 指向 `TBPJTG` (`0x6619a8`)。
- `0x1d2474..80` 随后用 `registerPlugin:` 注册该原生对象；`0x65f190` 是这个 selector 的引用。

结合原生四个配置槽 `wantSnapperAction1..4`，实验桥使用整数 1、2、3、4。这里只证明槽位基数与 setter 来源，不把槽位等同于不可变的 AI 功能；名称、标识符和处理函数全部保留 Hello 实现。原生注册函数还有配置筛选；桥保留 `shouldRegister`，不改授权，但尚未证明覆盖了所有原生启用条件。

## SHELLX 注册

- `+[SHELLXPluginManager sharedInstance]`：`0x167a8`。
- `registerPlugin:`：`0x16878`；检查 shouldRegister、非空 identifier，按 identifier 去重，添加实例后自动 sync。
- `syncPluginsToSettings`：`0x16b24`，提取 name/info/identifier/developer。会由 SHELLX 自己写菜单元数据，桥不直接写偏好。
- plugins getter：`0x17028`；保存插件实例的可变数组。
- 菜单条目为 `plugin_` + identifier，显示名读取 name；已有开关、排序、缓存仍可能影响可见性。

## 验证边界

协议 required selector 与 ABI 已逐项比较；动作参数为 32 位 int；不需要伪造同名协议或 Hook。

不将实验解释器的输出视为运行证据：它尚未完整模拟 ObjC 与初始化状态，运行曾到达步数上限。未解密/修改授权机制，没有调用 processImage，没有向 AI 发送测试图片。源码可编译性、Roothide 打包与真机图片处理需要分别验证，不能以本报告替代。
