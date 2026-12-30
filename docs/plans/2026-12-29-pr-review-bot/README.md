# PR 评审机器人 + 五段式 Review 报告格式（2026-12-29）

- 范围：`.github/workflows/pr-review.yml`、`.github/scripts/pr_review.py`、`split_pr_diff.py`、`pr_review_template.md` 及测试；`.claude/skills/code-remote-review/` 模板 / reviewer / validator 迁移到 cf-leads-dataflow 五段式报告（validator 兼容旧紧凑格式）。
- 评审：本地 `code-remote-review` skill / subagent 与 GitHub Actions 机器人共用同一五段式报告契约；`validate-review-report.mjs` 同时被本地流程与机器人 workflow 用于发布前校验。
- 门禁说明：本主题为 CI / 工具脚本与文档改动，不修改 Host 协议、iOS 应用与终端运行时；按 CLAUDE.md「docs-only / 非运行时改动可跳过运行时验收」，本主题不执行模拟器 UI 与 test-evidence-flow 验收，改以 Python `unittest`、Node `node --test`、Prettier/YAML 校验及 PR 机器人复审作为验证证据。

- 评论策略：每个 PR head commit 新增一条 review comment（marker 含该 commit SHA）；同一 commit 重跑时原地更新该 commit 的评论，不覆盖其他 commit 的历史评审。
- 增量范围：每次评审通过 `resolve_review_base.py` 解析上一条 bot 评论里的 commit SHA，diff 从「上次已评审 commit → 当前 HEAD」；首次评审或同一 commit 重跑时回退到完整 PR diff，保证新提交内容一定进入评审且不复述已解决旧问题。
