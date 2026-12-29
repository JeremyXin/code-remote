import json
import os
import pathlib
import urllib.error
import urllib.request


def main() -> None:
    base = (os.environ.get("DEEPSEEK_BASE_URL") or "https://api.deepseek.com").rstrip("/")
    model = os.environ.get("DEEPSEEK_MODEL") or "deepseek-flash"
    key = os.environ.get("DEEPSEEK_API_KEY", "")
    if not key:
        raise SystemExit("DEEPSEEK_API_KEY secret is not configured")

    diff = pathlib.Path("pr.diff.capped").read_text(encoding="utf-8", errors="ignore")
    stat = pathlib.Path("pr-stat.txt").read_text(encoding="utf-8", errors="ignore")

    docs = []
    for name in ("REVIEW.md", "PROJECT_CHECKLIST.md"):
        path = pathlib.Path(name)
        if path.exists():
            docs.append(f"### {name}\n{path.read_text(encoding='utf-8')[:12000]}")

    prompt = f"""你是 Code Remote 项目的代码审查机器人。请审查当前 PR 的改动。
请对照下面的审查规范，输出一份中文结构化报告：
- 第一行：Critical N / Major N / Minor N
- 问题按严重级别分组，每条包含：文件:行、问题、失败场景、修复建议
- 附：已检查未发现问题、未执行/无法判断项
只做审查，不要修改代码；不要泛泛而谈，不要捏造未看到的代码。

=== 仓库审查规范 ===
{chr(10).join(docs)}

=== 变更统计 ===
{stat}

=== Diff（超出上限可能被截断） ===
{diff}
"""

    payload = {
        "model": model,
        "messages": [
            {
                "role": "system",
                "content": "你是严谨的资深代码审查者，只基于给出的 diff 和规范输出结构化审查报告。",
            },
            {"role": "user", "content": prompt},
        ],
        "temperature": 0.2,
        "max_tokens": 8192,
        "stream": False,
        # deepseek-flash defaults to thinking mode; disable it so the whole token budget
        # goes to the review report instead of reasoning_content (empty content otherwise).
        "thinking": {"type": "disabled"},
    }
    request = urllib.request.Request(
        f"{base}/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {key}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=240) as response:
            body = json.load(response)
    except urllib.error.HTTPError as err:
        detail = err.read().decode("utf-8", errors="ignore")[:1000]
        raise SystemExit(f"DeepSeek API failed: HTTP {err.code}: {detail}")

    content = body["choices"][0]["message"]["content"].strip()
    if not content:
        raise SystemExit("DeepSeek returned an empty review")
    pathlib.Path("review.md").write_text(content, encoding="utf-8")


if __name__ == "__main__":
    main()
