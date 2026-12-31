# Lane B — Supply-chain / provenance review

**Subject:** Blood Browser 0.1.1, image `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; source at commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`. **Date:** 2026-12-29. Consolidated review: [security-review.md](../security-review.md).

Method: repo read as plain text; image pulled by digest and inspected with podman/skopeo; the image filesystem was obtained by `podman create` + `podman export` (the container was never started by this lane); release assets were downloaded as files, hashed, and never executed. No vulnerability scanner was installed or run by this lane (see Dependencies).

**Image ↔ source verdict: PARTIALLY TIED.**
The binary inside the image is **byte-for-byte identical** to the GitHub `v0.1.1` release asset: 26,864,592 bytes, sha256 `6cd83be6e387386ed6bb9106ce8cf79604e10cb27baed76771a5b1b610de897b`, and the release `.gz` verifies against the release `SHA256SUMS`. But the image is **not tied to the reviewed source commit**: three different commits are in play — the reviewed tree (`ffd5efa8…`, 2026-12-29), the BuildKit provenance attestation's `vcs:revision` (`9d93cb8b…`, 2026-12-25), and the commit the `v0.1.1` tag resolves to today (`e10f7525…`, 2026-12-25). Why the tag target and the attestation revision differ is unexplained, so the tag alone cannot be used as the commit anchor. (The arm64 binary ↔ release asset comparison is **untested**; only amd64 was compared.) What must actually be trusted: the publisher's GitHub account and release pipeline, GHCR serving the pinned digest, and the publisher's self-hosted CI runners. The `SHA256SUMS` and the binaries are served from the same origin, so the checksum protects against corruption and mirror tampering, **not** against a compromised publisher.

### High

**B-1. No cryptographic signing of the image or the release assets; only same-origin checksums.**
No cosign signature exists for the image (`manifest unknown` on the signature tag); no workflow references cosign/sigstore/attestation for releases. The one attestation present is an **unsigned** BuildKit provenance blob (SLSA provenance predicate, empty `builder.id`, `resolvedDependencies: false`). A compromise of the publisher's GitHub/GHCR credentials replaces binary, checksums, and image together, undetectably by any documented verification flow.

**B-2. No version or revision binding in the image metadata itself.**
`podman image inspect` shows empty annotations and only five labels (source, url, title, description, licenses) — no `org.opencontainers.image.version`, `.revision`, or `.created`. The only commit binding lives in the unsigned attestation (Lane B verdict above). Provenance depends entirely on that blob and on pinning by digest.

### Medium

**B-3. The published image is not built from source — and the repo's root Dockerfile is not the published image's Dockerfile.**
The root `Dockerfile:5-10` downloads a finished release binary via install.sh. The GHCR image was actually built by `packaging/docker/build.sh` from release assets (`.github/workflows/docker.yml:100-115`) using `packaging/docker/Dockerfile` (Debian 12 slim base), as the image history confirms. Reviewing the checked-out source therefore does not review what runs; trust shifts wholly to the release pipeline (B-1).

**B-4. Mutable tags, with fully automated daily version increments.**
GHCR carries `latest` and `0.1.1`–`0.1.12`; `publish.yml` runs on a daily cron and computes the next version as patch+1. The digest `sha256:47766d68…` is the only stable reference; anything not digest-pinned is silently upgradeable by the publisher's pipeline every day.

**B-5. Release binaries are built on self-hosted runners, not GitHub-hosted runners** (`programs.yml:42-47`, `release.yml:32`, `docker.yml:46,86`). Build integrity depends on a private runner fleet that is outside the public source and unauditable from the repo — combined with B-1, there is no signed evidence of what those runners produced.

**B-6. Unpinned base images and OS packages in both Dockerfiles** (`debian:12-slim` and `ubuntu:24.04` by tag; unversioned apt installs). Partial mitigation, observed: the provenance attestation records the resolved base-image and Dockerfile-frontend digests — the only record of what was actually used.

### Low

**B-7. install.sh executes the downloaded binary during install, and its receipt is an unsigned local hash** (`install.sh:38-55`; the receipt is a mode-644 file containing only the binary's sha256, written after install). It proves nothing to a third party and is locally rewritable. (Corroborates A-M5.)
**B-8. The bundled Public Suffix List snapshot carries no version or date** (`pkg/net/suffixes.blood:1-6`); its generator (`tests/net/psl.py`) reads a locally installed OS copy of the list. PSL age in any build is unknowable from the repo — a cookie/domain-boundary correctness risk that cannot be audited after the fact.
**B-9. No maintained changelog entry for 0.1.1** (`CHANGELOG.md` contains only "Unreleased" and defers to GitHub releases). Release contents must be reconstructed from the release page and commit history.

### Positives verified

- **The download path is disciplined:** HTTPS-only curl with redirect pinning, downloads staged in a trap-cleaned `mktemp -d`, and on checksum mismatch install.sh aborts ("doesn't match its SHA-256. Nothing was installed.", exit 1) **before** anything is placed (`install.sh:90-103`).
- **The toolchain pin is a real pin:** the build path refuses any Blood version other than 0.0.21 and verifies the toolchain installer against a hard-coded sha256 before running it (`install.sh:130-131,212-219`).
- **Package dependencies are commit- and hash-pinned:** `package.lock` lists 11 Blood packages, all from the Blood repo at a single commit, each with a per-package blake3 hash. (This closes Lane A's A-L4 lockfile question.)
- **Release assembly is checksum-complete** (`packaging/release.sh:43` generates `SHA256SUMS` over all binaries and notices; publishing jobs re-verify sums and re-assert tag→commit equality, `packaging/check-release.sh:7-8`). CI action references are mixed — some SHA-pinned, some tag-only.
- **Attribution is good, with one gap:** the image ships the MIT license, Unicode license, OFL, AVIF notice, the Blood notices file, and `THIRD-PARTY.md` under `/usr/share/doc/blood-browser/`, all verified against the source tree. The MPL-2.0 text for the Public Suffix List is referenced by link only — no MPL text file in the tree or the image.

---
