# Review Method

The repeatable process every review in this repository follows. It was used end-to-end for the first time on the [fbonsai review](../reviews/2026-12-28-fbonsai/summary.md) (2026-12-28).

## Principles

- **Nothing runs before it is reviewed.** Cloning is storage only. No build, test, import, install, or execution of the subject code until the static review passes and a human gives the go-ahead for that specific project.
- **Read-only review.** Lanes read source as text. Running the subject's own test suite counts as execution and is gated the same way.
- **Findings are verified by someone who did not produce them.** Lane reports are claims until an independent reviewer spot-checks the load-bearing ones against the source.
- **Every review ends in an explicit decision** — approved (with conditions), rejected, or blocked — recorded with the evidence.
- **Host details stay out of this repository.** Reviews name the upstream project, the pinned commit, artifact hashes, and generic environment facts (OS family, language runtime version). No hostnames, usernames, internal addresses, or credentials.

## Phase 0 — Intake and pinning

1. Clone the upstream repository into a dedicated third-party area (`~/repos/3rd/<repo>`).
2. Record the HEAD commit hash and confirm it matches the upstream's current commit.
3. Record the basics: license, age, release history, declared dependencies, language/runtime floor.

## Phase 1 — Static review, three lanes (parallel, read-only)

Each lane works from the source text only. The sweep script ([scripts/static-sweep.sh](../scripts/static-sweep.sh)) provides the mechanical first pass; lanes then read the relevant code in full.

**Lane A — core code**
- Filesystem effects: every `open()` mode, and any write/delete/rename/move/chmod surface. A read-only claim must be proven by the absence of write primitives, not assumed.
- Traversal behaviour: recursion, `os.walk`, symlink following, containment checks (or their absence, and whether the program claims any).
- Resource bounds: entry caps, recursion depth, queue sizes, cache caps. Unbounded scans of attacker-influenced directories are denial-of-service findings.
- Terminal/output injection: are untrusted strings (filenames, file contents) sanitised before they reach the terminal? Look for control/format/surrogate handling on every display path, including non-interactive output modes.
- Races between classification and use (TOCTOU), blocking reads on special files, encoding robustness.

**Lane B — execution surfaces**
- Every process launch: argv list or shell? Is untrusted input ever interpolated into a command string? Check `subprocess`, `os.system`/`popen`, `eval`, `exec`, `__import__`, `pickle`, `ctypes`.
- "Open"/"edit" features: what program runs, where its name comes from (environment variables are the user's own contract; filenames must be single argv elements, absolute paths preferred).
- Shell integration output (`--shell-init`, completions, rc snippets): is it a static template? Is every interpolated value validated?
- Generated code, config file loading, plugin/dynamic import behaviour.
- Network: any socket/HTTP/URL code at all. Environment variables read, and which of them can lead to execution.

**Lane C — packaging, CI, supply chain**
- Declared dependencies vs. reality; build backend; whether building executes project-authored code (setup scripts, custom hooks, code generation).
- Wheel/package payload: what actually ships vs. what is in the repo (demo, tests, fixtures excluded?).
- Encoded payloads, obfuscation, suspicious Unicode (zero-width, bidi controls), non-stock git hooks.
- Packaging templates (AUR, Homebrew, etc.): do they verify source integrity, or ship placeholders?
- CI/release workflows: token scopes, third-party action pinning (tag vs. commit SHA), unpinned tool installs, missing `permissions:` blocks, attestations/provenance.

## Phase 2 — Independent verification

A reviewer who did not write the lane reports spot-checks the claims the decision depends on, directly against the source: the dangerous-primitive sweep, the declared dependency list, and any specific defence a lane credited (for example, a sanitiser function). Disagreements are resolved by reading the code, not by majority.

## Phase 3 — Gated build

Only after the lanes pass and the go-ahead is given:

1. Build the distributable artifact (for Python: `python3 -m pip wheel . --no-deps`) from the pinned clone.
2. Record the artifact's SHA-256.
3. List and inspect the artifact's contents before installing; the payload must match what Lane C said ships.
4. Install per-user (`pip install --user`) from the local artifact — not from an index, not from a packaging template.

## Phase 4 — Jailed smoke test

First execution happens in a jail, on synthetic fixtures, with log-only verification ([scripts/jailed-smoke.sh](../scripts/jailed-smoke.sh)):

- bubblewrap: `--unshare-all`, `--cap-drop ALL`, `--die-with-parent`, no network, fake HOME, read-only system and install paths; only the fixture directory is writable/visible.
- Fixtures are chosen to exercise the review's specific claims: hostile filenames (raw ESC/OSC payloads), symlinks pointing outside the tree, special files, oversized directories where a DoS finding needs confirming.
- Output is captured to a log and checked mechanically (for example: zero raw ESC bytes in the output when the claim is that escapes are sanitised).
- Nothing is displayed on a real screen for verification; logs are the evidence.

Platform note (Fedora usr-merge): a minimal bwrap root needs `--symlink usr/lib64 /lib64` (and `lib`, `bin`, `sbin`) or no dynamically linked binary will start. A Python console script installed per-user also needs its site-packages on `PYTHONPATH` when HOME is faked, because the user site follows HOME.

## Phase 5 — Decision and record

- Verdict scale: PASS (no critical/high), PASS WITH CONDITIONS, BLOCKED (a finding must be resolved first), REJECT.
- The decision states what is approved (build/install/run), from what source (the pinned clone), and the re-review trigger (any version or commit change).
- A change record is written on the system where the change was made, and the review is published here: summary (< 5 minutes), full report, lane reports, and evidence (artifact manifest, smoke-test logs).

## Tooling

Used in the fbonsai review, all open source:

- `git` — clone and pinning
- `grep`/`ripgrep` — primitive and payload sweeps ([scripts/static-sweep.sh](../scripts/static-sweep.sh))
- Python 3 + `pip` — wheel build, zip listing, per-user install
- `bubblewrap` — the smoke-test jail
- `sha256sum` — artifact hashing

Candidate additions, not yet adopted: `bandit` and `semgrep` for automated Python static analysis, `pip-audit` for dependency advisories (relevant only for projects that have dependencies).
