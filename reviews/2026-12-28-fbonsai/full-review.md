# fbonsai 0.1.0 — Full Security Review

- **Project:** fbonsai — terminal file explorer that grows directories as an ASCII bonsai
- **Upstream:** https://github.com/TheCrappyActionFigureMaster/fbonsai (MIT, created 2026-12-22, no releases)
- **Commit reviewed:** `9a7d912e080a3eb19cc25d9f5b190955610e95fe`
- **Review date:** 2026-12-28
- **Environment:** Fedora 44, Python 3.14.10, pip 26.0.1
- **Verdict:** PASS — no critical or high findings
- **Decision:** Approved — build from the pinned clone, install per-user, jailed smoke test required before first run. Any version change requires a fresh review.

## Scope

Everything in the repository at the pinned commit:

- `src/fbonsai/` — 15 modules, ~145 KB: `app.py`, `layout.py`, `model.py`, `cli.py`, `panel.py`, `render_curses.py`, `render_ansi.py`, `opener.py`, `shell.py`, `scene.py`, `theme.py`, `width.py`, `wind.py`, `rng.py`, `__init__.py`, `__main__.py`
- `pyproject.toml`, `packaging/aur/PKGBUILD`, `packaging/homebrew/fbonsai.rb`
- `.github/workflows/ci.yml`, `.github/workflows/release.yml`
- `tests/` (9 test files, a TUI driver, a fixture generator) and `demo/` (recorder script and media)

## Method

The standing review method ([methods/review-method.md](../../methods/review-method.md)):

1. Clone to a dedicated third-party area and pin the HEAD commit. Cloning is storage only.
2. Three independent read-only lanes (below). Nothing is executed, imported, built, or tested during this phase.
3. A reviewer who did not write the lane reports independently spot-checks the load-bearing claims (dangerous-primitive sweep, declared dependencies, the filename sanitiser).
4. Gated build: wheel built with the standard backend, contents listed and inspected before install.
5. Jailed smoke test (bubblewrap: all namespaces unshared, all capabilities dropped, no network, fake HOME, read-only system paths) on a synthetic tree with hostile fixtures, output captured to logs. No real files browsed; log-only verification.

## Lane results

### Lane A — core code: PASS (detail: [lanes/lane-a-core-code.md](lanes/lane-a-core-code.md))

- No critical or high findings. The browsing core contains no write path at all: no `open(..., 'w'/'a')`, no remove/unlink/rename/mkdir, no `shutil`, no subprocess, no eval/exec. All `open()` calls are read-only.
- Terminal escape injection through filenames is properly defended: `sanitize()` in `width.py` replaces characters in Unicode categories Cc, Cs, Co, Cn, Cf (which covers ESC, C1 controls including OSC, DEL, newline/tab, bidi overrides, and lone surrogates) plus ZWJ with `?`, and is applied to filenames on every display path, to paths, and to previewed file contents.
- No recursive traversal exists (one `scandir` per level, manual navigation), so symlink cycles and deep trees cannot loop the program or exhaust the stack.
- **MEDIUM — unbounded directory scan.** `scan()` in `model.py` appends every entry of the browsed directory with no cap, and sorting/filtering builds several more full copies. A directory with ~10⁶ entries forces multiple in-memory copies of a million entry objects: high RAM/CPU, UI freeze or OOM. Local DoS only.
- **MEDIUM — `--print` layout cost scales with total subdirectory count.** The packer places every branch and the text renderer materialises the whole scene; tens of thousands of subdirectories cost minutes of CPU and large memory. Local DoS only.
- **LOW — symlinks followed by design.** Link targets are stat'ed, counted, and previewed; pressing the navigation key enters them. There is no containment check, but the program claims none, and links are marked `@` in the UI.
- **LOW — scan/use race.** Entries are classified once at scan time and re-resolved by path later; a concurrent writer swapping a file for a symlink can change what a preview shows or where navigation lands. Impact is limited to content the user can already read, on their own terminal.
- **LOW — background counter queue is unbounded at enqueue time** on directories with very many subdirectories (per-directory counting itself is capped at 1000 and skips network filesystems).

### Lane B — execution surfaces: PASS, clean (detail: [lanes/lane-b-execution-surfaces.md](lanes/lane-b-execution-surfaces.md))

- No `shell=True`, `os.system`/`os.popen`, `eval`, `exec`, `__import__`, `pickle`, or `ctypes` anywhere in the repository. Every process launch in the installed package is an argv list.
- Opening a file: text files go to the user's editor as `editor_cmd + [absolute_path]`; other files go to detached `xdg-open [path]`. The filename is a single argv element, so spaces, `;`, `$(...)`, backticks, quotes, or newlines in a name cannot inject a command; the absolute path also defeats leading-dash option attacks.
- The editor itself comes from the user's own `$VISUAL`/`$EDITOR` (split with `shlex`) — the standard Unix contract, not an injection surface from file or directory names.
- `--shell-init` prints a static shell function template. Its only interpolated value, the function name, is validated against `^[A-Za-z_][A-Za-z0-9_]*$`; a regression test asserts `fb; rm -rf /` is rejected. The directory fbonsai returns flows through a temp file at shell runtime, is quoted everywhere, and is only used after a directory-exists test.
- `cli.py` spawns nothing (no subprocess import). The package's only file write is the `--cwd-file` path, supplied by the invoking user's own shell wrapper.
- **No network code anywhere** in the package or the demo: no socket/HTTP/URL imports. The only occurrences of the word "socket" are file-type classification.
- `demo/record.py` uses `pty.fork`/`os.execvpe`/`shutil.rmtree` in the narrowest way (fixed argv, its own temp directory) and is excluded from the wheel.

### Lane C — packaging, CI, supply chain: PASS (detail: [lanes/lane-c-packaging-supply-chain.md](lanes/lane-c-packaging-supply-chain.md))

- Declared `dependencies = []` — the "no dependencies" claim is accurate. `requires-python = ">=3.8"`. Build backend is hatchling only; the version is read from `__init__.py` as text. No `setup.py`/`setup.cfg`, no build hooks, no post-install scripts: building a wheel executes no project-authored code beyond the standard backend.
- The wheel's payload is exactly the `src/fbonsai/` package (packages list in `pyproject.toml`); demo, tests, and fixtures are excluded. No base64 blobs, no pickle, no eval/exec in the tree; no zero-width or bidi smuggling in any text file; `.git/hooks` contains only stock samples.
- **MEDIUM — AUR packaging template would not verify its source.** `packaging/aur/PKGBUILD` ships `sha256sums=('SKIP')` with a placeholder maintainer line. Affects only someone building from that AUR template.
- **MEDIUM — release workflow token scope.** The release job holds `contents: write` and `id-token: write` (PyPI trusted publishing) while invoking tag-pinned third-party actions (`softprops/action-gh-release@v2`, `pypa/gh-action-pypi-publish@release/v1`). Affects the upstream project's own release integrity, not a local build.
- **LOW:** no action is SHA-pinned anywhere; CI installs its tools unpinned; `ci.yml` has no top-level `permissions:` block; the Homebrew formula is an unfilled template (placeholder SHA-256, fails closed); no release attestations or SBOM.

## Independent spot-checks (by the verifying reviewer)

- Whole-`src/` sweep for `shell=True`, `os.system`, `eval(`, `exec(`, `pickle`, `socket`, `urllib`: only file-type classification comments matched.
- `dependencies = []` confirmed directly in `pyproject.toml`.
- `sanitize()` read directly in `width.py`; implementation matches Lane A's description.

## Build

- Command: `python3 -m pip wheel . -w <outdir> --no-deps` in the pinned clone. Build isolation fetched only the hatchling backend.
- Artifact: `fbonsai-0.1.0-py3-none-any.whl`, 45,009 bytes, SHA-256 `ebadcd7d79acd8c6802cf08c30f880dc55e875e12fd3273d1e5f8b26d29e6206`.
- Contents inspected before install: the 16 `fbonsai/*.py` modules plus standard dist-info (METADATA, WHEEL, entry_points, LICENSE, RECORD). Nothing else.

## Install

- `python3 -m pip install --user --no-deps <wheel>` → package in the per-user site-packages, console script `fbonsai` in the per-user bin directory.
- No host configuration files changed; no shell rc files touched (the optional `--shell-init` integration was not installed).

## Smoke test (jailed)

bubblewrap with all namespaces unshared, all capabilities dropped, no network, fake HOME, read-only `/usr`, `/etc`, and the per-user install tree. Fixture: a synthetic tree with three subdirectories, a symlink to `/etc`, and a directory whose name contains a raw ESC + OSC-52 + BEL payload. Full logs: [evidence/smoke1.log](evidence/smoke1.log), [evidence/smoke2.log](evidence/smoke2.log).

- Both runs exited 0; the bonsai rendered with branches for the real subdirectories.
- The `/etc` symlink rendered as `etc-link@` and was not descended into.
- The payload directory rendered as `evil-?]52;c;SECRETB64?-dir/` — ESC and BEL replaced with `?`, the OSC-52 sequence broken. Total raw ESC bytes in the output: 0.
- Note: in the first run the payload was on a *file* name, which `--print` does not label individually (files appear as crown leaves with a count); the payload was moved to a directory name for the second run to exercise the label path.

## Decision

**Approved for use**, under these conditions:

- Build and install only from the pinned clone at the reviewed commit; do not install from PyPI or from the AUR/Homebrew templates.
- Any version change or new commit requires a fresh review.
- Accepted residual risks: local DoS on absurdly large directories; by-design delegation to the user's editor / `xdg-open` on an explicit keypress.

## Rollback

- Uninstall: `python3 -m pip uninstall -y fbonsai`
- Remove the clone and build/smoke artifacts.
