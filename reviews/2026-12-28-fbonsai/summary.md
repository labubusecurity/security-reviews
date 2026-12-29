# fbonsai 0.1.0 — Review Summary

**Project:** [fbonsai](https://github.com/TheCrappyActionFigureMaster/fbonsai) — a terminal file explorer that renders directories as an ASCII bonsai. Pure Python, zero dependencies, MIT.
**Reviewed at commit:** `9a7d912e080a3eb19cc25d9f5b190955610e95fe`
**Date:** 2026-12-28
**Verdict:** PASS — no critical or high findings
**Decision:** Approved. Built from the pinned local clone, installed per-user, and smoke-tested in a jail. Residual risks below are accepted.

## What was reviewed

The full repository at the pinned commit: 15 Python modules (~145 KB), packaging metadata, CI workflows, AUR/Homebrew packaging templates, tests, and demo tooling. Review was read-only — nothing from the repository was executed until the review passed.

## How

Three independent read-only lanes, followed by independent spot-checks of the load-bearing claims, a gated wheel build with content inspection, and a bubblewrap-jailed smoke test on a synthetic directory tree containing hostile fixtures. Full method: [methods/review-method.md](../../methods/review-method.md).

## Key results

- The browsing core is **read-only**: no write, delete, or rename operations anywhere in the package. The only file write in the program is the `--cwd-file` supplied by the user's own shell wrapper.
- **No command injection surface.** Every process launch is an argv list; an opened filename is passed as a single absolute-path argument.
- **No network code at all** — no socket, HTTP, or URL handling in the package.
- **Terminal escape injection is defended.** Filenames are sanitised (control, format, and surrogate characters replaced) on every display path. Proven live in the smoke test: a directory named with a raw ESC + OSC-52 + BEL payload rendered with the control bytes replaced, and the output contained zero raw ESC bytes.
- **Symlinks** are followed by design (marked `@`, never descended into silently in the tree view; the smoke test confirmed a symlink to `/etc` was shown, not expanded).

## Findings worth knowing

- **Medium ×2 — local denial of service only.** No entry cap on the browsed directory's main listing, and `--print` layout cost scales with subdirectory count. A directory with ~10⁶ entries or tens of thousands of subdirectories can freeze or exhaust the process. No privilege boundary is crossed.
- **Medium ×2 — upstream release pipeline, not the installed code.** The AUR packaging template ships `sha256sums=('SKIP')`, and the project's release workflow shares write/OIDC tokens with a tag-pinned third-party action. Neither affects a local build from the pinned clone.
- **Low:** by-design symlink following, a scan/use race with a concurrent writer in the browsed directory, an unbounded background counting queue on huge directories.

## Decision and conditions

Approved for use, built from the pinned clone (not from PyPI), installed per-user. The locally built wheel is `fbonsai-0.1.0-py3-none-any.whl`, SHA-256 `ebadcd7d79acd8c6802cf08c30f880dc55e875e12fd3273d1e5f8b26d29e6206`. Any version change requires a fresh review at the new commit.

## Detail

- Full review: [full-review.md](full-review.md)
- Lane A — core code: [lanes/lane-a-core-code.md](lanes/lane-a-core-code.md)
- Lane B — execution surfaces: [lanes/lane-b-execution-surfaces.md](lanes/lane-b-execution-surfaces.md)
- Lane C — packaging and supply chain: [lanes/lane-c-packaging-supply-chain.md](lanes/lane-c-packaging-supply-chain.md)
- Evidence: [evidence/manifest.txt](evidence/manifest.txt), [evidence/smoke1.log](evidence/smoke1.log), [evidence/smoke2.log](evidence/smoke2.log)
