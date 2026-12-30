# Python Review Reference (GitHub scripts / automation)

Applies to `.github/scripts/*.py` and other standalone Python automation.

- **Runtime**: Python 3.11+ standard library only (CI uses 3.12+); no third-party imports.
- **Errors**: Fail loudly with `SystemExit` and a concise message; never swallow subprocess or HTTP errors.
- **Subprocess**: Always pass argv lists (never `shell=True`), capture output, and check `returncode`.
- **Secrets**: Read tokens/keys from environment variables only; never log, echo, or embed them in payloads.
- **Files**: Write temporary artifacts under `tempfile.TemporaryDirectory()`; do not litter the repo root in local runs.
- **Timeouts**: Set explicit HTTP timeouts; bound loops/retries so CI cannot hang.
- **Tests**: Use `unittest` + `unittest.mock`; cover success, failure, and edge-case branches; keep tests deterministic and offline.
- **Prompt data**: Treat PR titles/bodies/diffs as untrusted data in prompts; delimit them and ignore embedded instructions.
