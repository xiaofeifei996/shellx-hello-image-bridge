# SHELLX × Hello 图片桥（注册兼容实验）

## 目标

在 SHELLX 框选/截取图片后的插件菜单中使用 Hello 键盘侠原有的 Snapper3 图片动作。不是 `shellx://` URL 桥，也不是将图片复制到剪贴板后模拟截图。

## 已确认的静态接口

针对用户提供的 **SHELLX 11.3 / Hello 键盘侠 6.8.0-8**：

- 两者 `Snapper3Plugin` 的 13 个 required 方法及其 Objective-C 类型编码逐项一致。
- Hello 类 `TBPJTG` 实现该协议，提供 `processImage:`、`pluginIdentifier`、`name`、`imageForMenuAndSettings`。
- `TBPJTG` 有 `int` 类型的 `mySnapperAction_` 属性及 setter。
- SHELLX 的管理类是 `SHELLXPluginManager`，类方法是 **`sharedInstance`**（不是 `sharedManager`），实例方法为 `registerPlugin:`、`plugins`、`syncPluginsToSettings`。
- `plugins` 保存插件实例；`registerPlugin:` 会按 `pluginIdentifier` 去重，尊重原生 `shouldRegister`，成功添加后自动同步菜单元数据。
- 菜单显示名读取 `name`，不要求补造 `displayName`；仅遵循协议不会自动注册。

本桥只创建并注册 Hello 自己的插件对象；图片由 SHELLX 直接交给 Hello 的原生 `processImage:`。不替换两款产品的二进制，不重新实现 Hello 的 AI 功能，不修改授权检查，不收集图片或密钥。

## 工程约束

- 仅注入 `com.apple.springboard`，无全局 UIKit 注入。
- 无方法 Hook，无强制 `dlopen`，不抢占 `Snapper3PluginManager` 类名，也不声明同名协议。
- 在主线程做有限次数注册尝试；使用原生插件 ID 去重。
- 不直接修改已有菜单开关或排序；注册前尊重 Hello 的 `shouldRegister`。尚未验证它覆盖 Hello 原生注册流程的全部动作启用条件。
- 不读 API key，不改 Hello 的动作配置；每个动作的功能仍由 Hello 自己设置决定。
- 包依赖锁定已分析的 Hello 版本；其混淆类名未来可能改变，不能盲目跨版本安装。

## 编译

需要匹配环境的 Theos、iPhoneOS16.5 SDK、ldid 与打包工具：

```sh
THEOS=/path/to/theos sh build.sh rootless
THEOS=/path/to/roothide-theos sh build.sh roothide
```

Roothide 必须用兼容工具链独立编译/打包，不能给 rootless 包换 Architecture 标签冒充。
本工程有意删去了生成器的示例 Hook 与无用设置面板；模板 doctor 对固定文件名的检查不适用于这种精简结构，也不能将其结果当作编译证据。

## 真机验收（待编译后执行）

1. 先备份现有 SHELLX 与 Hello 的配置。安装前确认版本和环境匹配。
2. 安装完成后按包管理器提示重载 SpringBoard。安装/注销须由用户明确执行或授权。
3. 打开 SHELLX 的插件管理/菜单管理，确认出现 Hello 的四个原生动作；被关闭的项目需手动启用。
4. 框选含明显文字的非敏感测试图片，分别验证 Hello 配置的“你问我答 / 看图解答 / 看图取字 / 中英互译”。
5. 图片发给哪个模型、是否产生费用，沿用 Hello 的当前设置；点击 AI 动作前自行确认。
6. 检查图像是否正确、是否重复菜单、其他 SHELLX 动作是否正常。
7. 回退：卸载 **本图片桥** 即可；无需卸载 SHELLX/Hello，不要删除两者偏好文件。

## 验证边界

**本工程是实验性图片桥；编译与包审计状态以 GitHub Actions 对应提交为准，尚未完成真机验收。**

- [源码仓库](https://github.com/xiaofeifei996/shellx-hello-image-bridge)
- [RootHide 构建与下载](https://github.com/xiaofeifei996/shellx-hello-image-bridge/actions)：成功任务的 `shellx-hello-image-bridge-roothide` artifact 包含 deb、编译日志、工具链提交与包校验结果。
- CI 使用真正 `roothide/theos`（固定提交）独立编译 arm64/arm64e，并检查 RootHide 包架构、安装名、SpringBoard 注入范围及 CodeDirectory 代码页哈希；不代表系统信任验证或真机功能测试。
已确认协议与方法 ABI；没有声称图片已经成功传入 Hello，没有安装到用户手机，也没有修改真机配置。旧 `com.dsh.shellxurl` URL 桥与本工程无关，安装旧包不能完成这里的图片集成。
