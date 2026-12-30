import collections
import pathlib
import re

CAP_BYTES = 190000
CODE_PREFIXES = ("ios/", "host/", "e2e/", "scripts/", ".github/", ".claude/")
KEY_DOC_NAMES = {"README.md", "design.md", "plan.md", "final.md", "DECISIONS.md"}
EXCLUDED_PREFIXES = ("docs/acceptance/",)
EXCLUDED_SUBSTRINGS = ("/test/acceptance/", "/design/assets/")
EXCLUDED_SUFFIXES = ("/design/prototype.html",)


def _path_from_chunk(lines: list[str]) -> str:
    for prefix in ("+++ ", "--- "):
        for line in lines:
            if not line.startswith(prefix):
                continue
            value = line[4:].strip()
            if value == "/dev/null":
                continue
            value = value.strip('"')
            if value.startswith(("a/", "b/")):
                return value[2:]
            return value
    if lines and lines[0].startswith("diff --git "):
        rest = lines[0][len("diff --git ") :]
        if " b/" in rest:
            return rest.split(" b/", 1)[1].strip().strip('"')
    return "unknown"


def _is_excluded(path: str, chunk: str) -> bool:
    if "GIT binary patch" in chunk or "Binary files " in chunk:
        return True
    if path.startswith(EXCLUDED_PREFIXES):
        return True
    if any(part in path for part in EXCLUDED_SUBSTRINGS):
        return True
    return path.endswith(EXCLUDED_SUFFIXES)


def _priority(path: str) -> int:
    if path.startswith(CODE_PREFIXES) or "/" not in path:
        return 0
    name = path.rsplit("/", 1)[-1]
    if path.endswith(".md") and (name in KEY_DOC_NAMES or "/review/" in path):
        return 1
    return 2


def split_diff_details(raw: str, cap: int = CAP_BYTES) -> tuple[str, list[str], list[str]]:
    """Return (kept diff, skipped reviewable paths, excluded artifact paths)."""
    chunks: list[str] = []
    current: list[str] = []
    for line in raw.splitlines(keepends=True):
        if line.startswith("diff --git ") and current:
            chunks.append("".join(current))
            current = [line]
        else:
            current.append(line)
    if current:
        chunks.append("".join(current))

    entries = []
    excluded: list[str] = []
    for index, chunk in enumerate(chunks):
        path = _path_from_chunk(chunk.splitlines())
        if _is_excluded(path, chunk):
            excluded.append(path)
            continue
        entries.append((_priority(path), index, path, chunk))
    entries.sort(key=lambda item: (item[0], item[1]))

    kept: list[str] = []
    skipped: list[str] = []
    size = 0
    for _, _, path, chunk in entries:
        chunk_bytes = len(chunk.encode("utf-8"))
        if size + chunk_bytes <= cap:
            kept.append(chunk)
            size += chunk_bytes
        else:
            skipped.append(path)
    return "".join(kept), skipped, excluded


def split_diff(raw: str, cap: int = CAP_BYTES) -> tuple[str, list[str]]:
    kept, skipped, _ = split_diff_details(raw, cap)
    return kept, skipped


def _excluded_summary(excluded: list[str]) -> list[str]:
    counts: collections.Counter[str] = collections.Counter()
    for path in excluded:
        if path.startswith("docs/acceptance/"):
            key = "docs/acceptance/"
        else:
            match = re.match(r"(docs/plans/[^/]+/test/acceptance/)", path)
            key = match.group(1) if match else path.rsplit("/", 1)[0] + "/" if "/" in path else path
        counts[key] += 1
    return [f"- {key}: {counts[key]} files" for key in sorted(counts)]


def main() -> None:
    raw = pathlib.Path("pr.diff").read_text(encoding="utf-8", errors="ignore")
    kept_text, skipped, excluded = split_diff_details(raw)
    pathlib.Path("pr.diff.capped").write_text(kept_text, encoding="utf-8")
    pathlib.Path("pr-unreviewed.txt").write_text("\n".join(skipped), encoding="utf-8")
    summary = _excluded_summary(excluded)
    pathlib.Path("pr-excluded.txt").write_text(
        f"{len(excluded)} non-reviewable artifact/binary files excluded from the review diff:\n"
        + "\n".join(summary),
        encoding="utf-8",
    )
    kept_files = kept_text.count("diff --git ")
    print(
        f"diff kept_files={kept_files} skipped_files={len(skipped)} "
        f"excluded_files={len(excluded)} bytes={len(kept_text.encode('utf-8'))}"
    )


if __name__ == "__main__":
    main()
