# 1.0.0-15 取字/翻译别名问题分析与修复说明

## 已确认的根因

1. 1.0.0-15 的 `SettingsNames` 只接受
   `cn.zqbb.snapper3.plugin.ai.action.2`，菜单行也只匹配
   `plugin_cn.zqbb.snapper3.plugin.ai.action.2`。因此 action.3「取字」和
   action.4「翻译」没有进入桥接层的名称映射。
2. 1.0.0-15 只在 `SSMenuOrderController` 首次生成 cell 时覆盖标题，没有
   hook SHELLX 原生的 `reloadSpecifiers`。SHELLX 保存别名并重建菜单行后，
   当前页面仍可能保留旧标题，重新进入页面又可能从另一份菜单配置读到不同名称。
3. 原生 `SSMenuOrderController` 自己包含
   `promptRenameForItem:atIndex:` 和 `saveConfig`，静态反汇编显示原生路径处理
   `customName` 并保存菜单配置。1.0.0-15 桥接没有 hook 这两个方法，也没有写入
   SHELLX 偏好，因此不能把原生保存失败归因于桥接写坏了 `customName`。

## 修复内容

- action.1–4 使用完整 identifier 精确映射，不按排序位置猜测动作。
- `customName` 保持 SHELLX 原生别名优先；Hello 元数据只作为缺少别名时的显示回退。
- 同时读取 `AreaInitialMenuConfig` 与 `AreaActionMenuConfig`，逐动作记录两边状态，
  最近修改的一边生效并同步显示到两个 Preferences 菜单页和 SpringBoard 两个菜单栏。
- 清空别名或 SHELLX「恢复默认」后的缺失菜单键视为有效空配置，先回退到另一菜单的
  别名，再回退到 Hello 当前名称；只有 plist 暂时不可读才保留上次显示。
- hook `SSMenuOrderController` 的 `reloadSpecifiers`，并在 cell 重建时按当前
  `items` 重新解析，所以修改别名后不必离开页面再进入。
- SpringBoard 仅修改显示标题，不写 SHELLX 配置、不改变排序、启用状态或图标。

## 验证范围

已通过静态回归：

- merged-source regression：77 assertions
- source structure：PASS
- Settings command：11/11
- URL matcher：2839 assertions
- Python syntax compilation：PASS

macOS Foundation host fixture 和真实设备 UI 尚未在本环境完成；CI 的构建包仍需在
RootHide Theos/macOS runner 上生成。真机验收应分别编辑 action.3/action.4，验证当前页、
重新进入 Preferences、SpringBoard 初始菜单和框选菜单的显示，以及恢复默认后的回退。
