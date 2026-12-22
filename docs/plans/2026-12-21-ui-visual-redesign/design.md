# App 整体视觉改版 & App Icon — 设计定稿

> 定稿日期：2026-12-22 · 状态：已获用户确认（MONOLITH 视觉基底 + PULSE 品牌图标 + 精修桌面/状态卡片与交互升级）
> 规范汇总见根目录 `DESIGN.md`。

## 定稿决策

1. **视觉方向：MONOLITH（去蓝极简黑白 + 暖陶单强调）**
   - 浅色默认 `#FAFAFA` 画布 + `#FFFFFF` 卡片 + `#E4E4E7` 1px 细边 + `#0E0E10` 黑底白字主按钮；
   - 深色 `#09090B` 碳黑画布 + `#131316` 卡片 + `#26262C` 细边 + `#FAFAFA` 白底黑字主按钮；
   - 摒弃通用蓝黑配色，全局唯一品牌强调色统一为暖陶色 `#C85934`（深色 `#E06D46`），与桌面 Claude 及 PULSE 图标自然呼应；绿/琥珀/红仅作语义状态点。
2. **App 图标：#4 `PULSE`（终端火花 `>!`）**
   - 源文件：`design/assets/icon-v5-pulse.svg` / `icon-v5-pulse.png`（1024×1024，无透明无圆角）；
   - 接入 `ios/CodeRemote/Assets.xcassets/AppIcon.appiconset`、`BrandIcon.imageset`，并同步 `docs/assets/logo.svg`。
3. **核心界面与交互落地**
   - **分体式 Liquid Glass 底部栏**（`MainTabView.swift`）：3-Tab 毛玻璃胶囊（保留 `tabBar-sessions` / `tabBar-terminals` / `tabBar-settings`）+ 支持右侧独立圆形快速操作按钮；
   - **会话页**（`SessionListView.swift`）：顶部实时主机切换胶囊（点击弹出 `MachineSwitcherSheet` 秒切/重连/添加电脑）+ 精修版实时状态卡片（品牌小标 + 主机在线点 + 活跃计数胶囊 + 一键终端入口）+ MONOLITH 克制卡片与等宽路径；
   - **对话页**（`ClaudeChatView.swift`）：哑光黑用户气泡、可折叠工具调用/结果卡片、克制权限审批卡（黑底主按钮「允许」）、输入框上方实时权限模式切换胶囊（默认 / 自动编辑 / 仅规划）；
   - **终端页**（`TerminalView.swift`）：微高光物理键帽风格快捷键栏、暖陶武装 `Ctrl` + 提示条、`⋯` 菜单新增快捷切换其他运行中终端；
   - **配对页 & 设置页 & 终端管理页 & 路径选择**（`PairingView.swift` / `SettingsView.swift` / `TerminalManagerView.swift` / `WorkspacePicker.swift`）：统一接入 `BrandMarkView`（PULSE 真图标）、黑白中性圆角图标块、步骤代码块一键复制、消除彩虹图标与蓝紫渐变。
4. **测试与兼容**
   - 不改动 `host/src/protocol.ts` 与既有无障碍标识（`accessibilityIdentifier` 只放叶子控件）；
   - 全量通过 `CodeRemoteTests`（12 例）+ `./e2e/run-ios-ui-tests.sh`（5 例 + 17 截图）+ 真机安装验证。
