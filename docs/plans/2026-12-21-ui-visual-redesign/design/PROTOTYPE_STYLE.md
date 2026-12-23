# Code Remote · UI 交互原型展示规范（Route B Prototype）

> 固化日期：2026-12-23。后续每次 UI 设计阶段的可点击交互稿，统一按本规范产出的 HTML 原型展示，供用户直接确认。

## 1. 参考样本

- 字体/排版对比样本：`prototype-route-b-type.html`
- 单流程交互样本：`prototype-bg-attach.html`（三列关键状态 + 顶部 pill 控制 + 可点击手机）
- 本地预览：`http://127.0.0.1:8765/prototype-route-b-type.html`、`http://127.0.0.1:8765/prototype-bg-attach.html`
- 字体与许可：`assets/chat-reading-fonts/`（Geist / GeistMono TTF + OFL.txt）

## 2. 页面外壳（必须一致）

- 页面底色：浅色 `#EFEFF1` / 深色 `#070709`；页面文字 `#111113` / `#F5F5F7`，次级 `#6C6C75` / `#8E8E98`。
- 字体：`Geist`（正文/标题）+ `GeistMono`（技术标签、路径、命令）；本地 `@font-face` 引用 `assets/chat-reading-fonts/*.ttf`，**不依赖外网 CDN**。中文由系统苹方回退。
- 顶栏 `.top-bar`（max-width 1320，padding 20px 24px 12px）：
  - 左侧 `h1` 20px/600，字距 `-0.025em`；下方 `p` 12.5px 次级色，一句话说明本次设计。
  - 右侧 `.controls` 为若干 `.pill-group` 胶囊分段按钮：至少包含 `浅色 / 深色` 切换；有演示态（如模拟转换、模拟加载）时同样做成 pill-group；可附 `重置演示`。
- 主舞台 `.compare`：桌面 3 列网格（`repeat(3, minmax(0, 1fr))`，gap 24，max-width 1320），窄屏 2 列再 1 列。
- 每列 `.col`：上方 `.col-head`（max-width 368）包含：
  - `.tag`：等宽 10px 小标签（如 `会话列表 · 可点击`），需要强调的列用 `.tag.rec` 黑白反转；
  - `h2` 16px/600 写清该屏名称；
  - `p` 12px 写清「这一屏演示什么 / 可以点什么」。
- 手机壳 `.phone`：**368×790**、圆角 52、9px 边框、深色金属渐变与柔和阴影；内部 `.screen` 圆角 43。
- 手机内配色严格使用 Route B 语义变量（与 `ios/CodeRemote/Theme.swift` 同步）：
  - 浅色：`--bg #FFFFFF`、`--bg-grouped #F2F2F7`、`--surface #FFFFFF`、`--subtle #F4F4F6`、`--line #EFEFF2`、`--ink #111113`、`--ink-2 #6E6E77`、`--ink-3 #A8A8B2`、`--cta #111113`、`--cta-ink #FFFFFF`、`--live #16A34A`、`--warn #C27803`、`--warn-bg #FDF6E7`。
  - 深色：`--bg #0B0B0D`、`--surface #16161A`、`--subtle #1D1D22`、`--line #232329`、`--ink #F3F3F6`、`--ink-2 #8E8E98`、`--ink-3 #575761`、`--cta #F5F5F7`、`--cta-ink #0B0B0D`、`--live #22C55E`、`--warn #F59E0B`。
- 手机内必须有状态栏（时间 + 信号 + 电池 + 灵动岛）与底部 home indicator（细条）；正文标题沿用 Geist 600 收紧字距（25px / `-0.038em`）。
- 终端预览用始终深色 `#0c0d10` 底 + `GeistMono`。

## 3. 交互与内容规则

- 原型必须**真实可点**：用户提到的关键按钮、切换、底部面板、复制反馈、禁用/加载/空态/错误态都要能触发并看到变化；不能只有静态截图。
- 一次设计展示 2–3 个关键状态并排（如「列表 / 引导面板 / 终端管理」），每列都可以独立操作；跨列有共享状态时保持同步（如模拟转换后各行徽标更新）。
- 演示控制放在顶栏 pill-group，不额外造左侧说明栏或右侧注释栏；说明写在各列 `.col-head` 与页面副标题里。
- 文案全中文；命令、路径、sessionId 等用 `GeistMono`；不出现英文占位符或内部协议 code。
- 原型中的操作均为本地演示：不连接 Host、不发起真实 API、不真正执行终端命令/写文件；复制按钮可以使用剪贴板 API，失败时给出降级提示。
- 不引入外部图片/外链脚本；图标用内联 SVG（统一 1.7 线宽、圆角端点）。
- 支持 `prefers-reduced-motion`；动效短促克制（0.16–0.26s），不用花哨动画。

## 4. 文件位置与预览

- 架构/交互稿放在主题目录：`docs/plans/<YYYY-MM-DD>-<slug>/design/prototype.html`，并复制 `assets/chat-reading-fonts/` 到同目录的 `assets/` 下（或直接引用已有相对路径）。同一主题的「当前定稿原型」沿用 `prototype-*.html`。
- 本地预览（跨设备同 Wi-Fi 也能打开）：
  ```bash
  python3 -m http.server 8765 --bind 0.0.0.0 --directory docs/plans/<topic>/design
  ```
  如果现有 `http://127.0.0.1:8765` 服务已经在托管 `docs/plans/2026-12-21-ui-visual-redesign/design`，可直接把原型放在该目录以复用地址。
- 提交给用户前，必须用本机 Chrome（arm64）打开并验证：3 列渲染正常、关键交互路径可走通、浅/深色可切换、移动端宽度无横向溢出、控制台无 JS 异常；把预览 URL 和「建议点哪里」一并发给用户，等待确认后再实现代码。

## 5. 新主题原型骨架

```html
<!doctype html>
<html lang="zh-CN" data-mode="light">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <title>Code Remote · <主题名> · Route B 交互预览</title>
  <style>
    @font-face { font-family: Geist; src: url('assets/chat-reading-fonts/Geist-Regular.ttf') format('truetype'); font-weight: 400; }
    @font-face { font-family: Geist; src: url('assets/chat-reading-fonts/Geist-Medium.ttf') format('truetype'); font-weight: 500; }
    @font-face { font-family: Geist; src: url('assets/chat-reading-fonts/Geist-SemiBold.ttf') format('truetype'); font-weight: 600 800; }
    @font-face { font-family: GeistMono; src: url('assets/chat-reading-fonts/GeistMono-Regular.ttf') format('truetype'); font-weight: 400 600; }
    /* 复制 prototype-route-b-type.html 的 :root / .top-bar / .pill-group / .compare / .col-head / .phone / .screen 样式 */
  </style>
</head>
<body>
  <header class="top-bar">
    <div><h1>主题名 · Route B 交互预览</h1><p>一句话描述本次设计与演示目标</p></div>
    <div class="controls"><!-- 浅色/深色 + 演示态 pill-group --></div>
  </header>
  <main class="compare">
    <!-- 2~3 个 .col：.col-head(.tag/.rec + h2 + p) + .phone > .screen -->
  </main>
</body>
</html>
```

## 6. 自检清单

- [ ] 顶栏有标题/副标题 + pill-group（浅/深色 + 必要演示态）且在移动端换行正常
- [ ] 2–3 个并排手机（368×790），每列有 tag/h2/说明
- [ ] Route B 令牌、Geist/GeistMono 本地字体、状态栏与 home indicator
- [ ] 所有关键交互可点、有即时反馈，浅/深色均可读
- [ ] 已用 Chrome 验证无 JS 错误、无横向溢出
- [ ] 已把预览地址与操作指引发给用户，等待确认后再写 SwiftUI/Host 代码
