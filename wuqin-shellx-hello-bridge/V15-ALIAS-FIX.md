# 1.0.0-15 取字/翻译别名问题分析与修复说明

## 已确认的问题范围

1. 1.0.0-15 的 `SettingsNames` 元数据快照解析和菜单行覆盖只处理
   `cn.zqbb.snapper3.plugin.ai.action.2`，所以 action.1、action.3「取字」和
   action.4「翻译」的新名称不会通过这一显示回退路径应用。
2. `customName` 是 SHELLX 菜单项自己的原生别名字段。桥接遇到非空 `customName`
   会跳过标题覆盖，也没有调用 SHELLX 的改名/保存方法或写入 SHELLX 偏好。
   因此“原生别名本身无法保存”尚未证实为桥接问题，不能把本次改动宣称为其修复。

## 本次最小修改

- 只扩展 `SettingsNames`：按完整 action identifier 读取 action.1–4 的元数据名，
  再将 `plugin_<identifier>` 精确映射到对应菜单行，不按行序猜动作。
- 保留 SHELLX 原生 `customName` 优先级；此处只改可见 cell 标题，不写入或清除菜单偏好。
- 快照中某个 action identifier 重复时拒绝该动作的覆盖；变化检测扩展到四个动作，
  让现有的有界刷新重试能识别任一动作的名称变化。
- 未引入 v39 的双菜单仲裁、状态记录或额外 Preferences/SpringBoard 菜单 hook。

本改动针对的是“Hello 动作元数据名称没有反映到 SHELLX 菜单展示”的遗漏；
它不承诺修复 SHELLX 原生 `customName` 的持久化问题，也不改变两份菜单配置间的同步规则。

## 当前验证

- merged-source static regression：67 assertions（静态结构检查）
- Settings command：11/11
- URL matcher：2839 host assertions
- Python syntax compilation：PASS
- macOS Foundation host runtime fixture：尚未在 iSH/Linux 执行
- RootHide 双架构构建、deb 体积及设备 UI：尚未验证

修复包须从 v15 commit `571a35ebf399e7539f3a7f5f053f97a9fd082e3f` 的完整树构建，
不能在 v39 工作树上只替换单个文件；构建结果应以实际 CI artifact 和 SHA256 为准。
