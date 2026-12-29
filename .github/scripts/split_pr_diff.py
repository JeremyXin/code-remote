import pathlib

CAP_BYTES = 160000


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


def split_diff(raw: str, cap: int = CAP_BYTES) -> tuple[str, list[str]]:
    """Keep whole per-file diff chunks up to cap bytes; return kept text and skipped file paths."""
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

    kept: list[str] = []
    skipped: list[str] = []
    size = 0
    for chunk in chunks:
        lines = chunk.splitlines()
        path = _path_from_chunk(lines)
        chunk_bytes = len(chunk.encode("utf-8"))
        if size + chunk_bytes <= cap:
            kept.append(chunk)
            size += chunk_bytes
        else:
            skipped.append(path)
    return "".join(kept), skipped


def main() -> None:
    raw = pathlib.Path("pr.diff").read_text(encoding="utf-8", errors="ignore")
    kept_text, skipped = split_diff(raw)
    pathlib.Path("pr.diff.capped").write_text(kept_text, encoding="utf-8")
    pathlib.Path("pr-unreviewed.txt").write_text("\n".join(skipped), encoding="utf-8")
    kept_files = kept_text.count("diff --git ")
    print(f"diff kept_files={kept_files} skipped_files={len(skipped)} bytes={len(kept_text.encode('utf-8'))}")


if __name__ == "__main__":
    main()
