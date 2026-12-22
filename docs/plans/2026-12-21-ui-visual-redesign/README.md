# App 整体视觉风格改版 + App 图标（2026-12-21）

## 目标

- 摆脱当前「蓝白系统默认」观感，建立有辨识度、有科技感的开发者工具视觉识别
- 产出 3 套完整视觉方向（含手机界面 mockup、色板、字体、签名元素、App 图标）供用户确认
- 确认方向后统一落地 SwiftUI 主题 token、各页面视觉改版、`Assets.xcassets` App 图标，并重新截图/AI 视觉自检

## 范围

- 设计阶段（当前）：`design/r1.md` + 3 张方向概念板 + 3 个 1024×1024 图标候选
- 实现阶段（待确认后）：`DESIGN.md`、SwiftUI Theme（颜色/字体/材质/圆角/间距/动效）、SessionList / Terminal / Settings / Pairing / ClaudeChat / TerminalManager、AppIcon、README 品牌图同步
- 不做：功能行为变更（仅视觉与交互质感）；不改协议与 Host

## 状态

**已完成设计与正式代码落地（2026-12-22）**：定稿 **MONOLITH**（极简黑白 + 暖陶单强调）+ **#4 PULSE（`>!`）** 品牌图标，已接入 `Assets.xcassets`、`Theme.swift` 与全套 SwiftUI 视图；iOS 单测 12/12、模拟器 UI 测试 5/5（17 张截图）全部通过。

## 参考规范

`impeccable`（`~/.claude/skills/impeccable`）+ `frontend-design` + `apple-design`；模式：Operate（工具类 App，常规 iOS 导航/控件保持标准，世界只提供字体、配色、密度与一个签名动作）。

## 产物索引

- 设计定稿：`design.md` + 根目录 `DESIGN.md`
- 精修预览：`design/prototype-monolith-final.html`（4 枚零蓝色旗舰图标 + 新版可交互桌面 Widget 实景）
- 定稿品牌图标：`design/assets/icon-v5-pulse.{svg,png}` → 已接入 `ios/CodeRemote/Assets.xcassets/AppIcon.appiconset`、`BrandIcon.imageset` 与 `docs/assets/logo.svg`
- 验收截图：`docs/acceptance/screenshots/`（17 张全量刷新）
- 历史探索：`design/r1.md`～`r4.md`、`design/prototype*.html`
