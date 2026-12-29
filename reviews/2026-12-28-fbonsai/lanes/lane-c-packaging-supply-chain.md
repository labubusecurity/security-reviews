# Lane C — Packaging, CI, and Supply Chain

Scope: `pyproject.toml`, `packaging/aur/PKGBUILD`, `packaging/homebrew/fbonsai.rb`, `.github/workflows/{ci,release}.yml`, `.git/hooks/`, plus repo-wide sweeps for encoded payloads, dangerous primitives, and smuggled Unicode. Read as text only; nothing executed.

**Verdict: PASS.** The "no dependencies" claim is accurate, the build is a standard hatchling build with no project-authored code execution, and the wheel payload is exactly the package. The medium findings concern the upstream project's own distribution pipeline (AUR template, release workflow), not a local build from the pinned clone.

## Findings

### 1. MEDIUM — AUR PKGBUILD would not verify its source
`packaging/aur/PKGBUILD` ships `sha256sums=('SKIP')` and a template maintainer line (`Your Name <you@example.com>`). It is an unfilled template, but if published to the AUR as-is, `makepkg` would build whatever tarball the URL returns with no integrity check. Impact: only on someone installing via that AUR package. It does not affect the GitHub source or a local build.

### 2. MEDIUM — Release workflow: write + OIDC tokens in a job running tag-pinned third-party actions
The release workflow's publish job holds `contents: write` and `id-token: write` (PyPI trusted publishing) at job level while invoking third-party actions pinned by tag/branch rather than commit SHA (`softprops/action-gh-release@v2`, `pypa/gh-action-pypi-publish@release/v1`). If either action's tag were moved or the action compromised, that job's tokens would let it rewrite release assets and publish to PyPI as the project. Standard-but-lax posture for a five-day-old hobby project; noted because the same job holds the PyPI OIDC grant. First-party `actions/*` uses are also tag-pinned.

### 3. LOW — No SHA pinning anywhere; CI tool installs unpinned
Every action in both workflows is tag-pinned, and CI installs its build/test tooling from PyPI with no version pins and no hash checking. CI runs with the default token and no secrets beyond it, so the blast radius is a poisoned CI run rather than a release compromise.

### 4. LOW — `ci.yml` has no top-level `permissions:` block
CI therefore runs with the repository's default `GITHUB_TOKEN` permissions. Best practice is an explicit `permissions: contents: read`. The release workflow does scope its job explicitly (see finding 2).

### 5. LOW — Homebrew formula is an unfilled template (fails closed)
The formula's URL points at a placeholder example domain and its `sha256` is the all-zeros placeholder, which can never match — the formula cannot install anything as shipped. Not a vulnerability; recorded so nobody mistakes it for a working, verified install channel.

### 6. INFO — No release attestations or provenance
No build attestations, no SBOM, no signed releases. Combined with finding 2, a PyPI consumer has only TLS and the project's account standing between them and the artifact. The mitigation used in this review is to build from the pinned git clone instead of consuming PyPI.

## Clean / verified

- **Zero-dependency claim is true.** `pyproject.toml` declares `dependencies = []`. Dev extras are `pytest` only. Nothing in `src/` imports anything outside the standard library.
- **Python floor:** `requires-python = ">=3.8"`.
- **Build backend:** hatchling only. No `setup.py`, no `setup.cfg`, no custom build hooks. The version is read from `__init__.py` as text (`__version__ = "0.1.0"`); building a wheel does not execute project-authored code beyond the standard backend.
- **Wheel payload:** the packages list ships only the `src/fbonsai` package, with the single console script `fbonsai = "fbonsai.cli:main"`. Demo media and tests are not in the wheel.
- **No encoded or obfuscated payloads.** Repo-wide sweeps found no base64 blobs, no pickle/marshal, no `eval`/`exec`/`compile`, no `os.system`/`shell=True`, no subprocess in the shipped package at all.
- **No Unicode smuggling.** No zero-width or bidirectional-control characters in any text file.
- **Git hooks:** `.git/hooks/` contains only the stock `*.sample` files.
- **Tests are hermetic.** No network in tests; file writes only into pytest temp dirs. (Tests do execute the application itself, so running the upstream test suite counts as running the code and is gated like any other execution.)
- **Demo assets** are data only and are not shipped in the wheel.
