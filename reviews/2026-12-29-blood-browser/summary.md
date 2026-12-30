# Blood Browser 0.1.1 + 0.1.12 — Review Summary

**Project:** [Blood Browser](https://github.com/context-dot-dev/blood-browser) — a headless browser written from scratch in the Blood programming language: HTML, CSS, layout, and JavaScript in one ~26 MB binary, no Chromium. MIT.
**Reviewed at commit:** `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`
**Images trialled:** `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`, and the latest release `0.1.12` at digest `sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306`
**Date:** 2026-12-29
**Verdict:** PASS-with-notes — 0 critical, 5 high, 11 medium, 11 low
**Decision:** Approved for one pattern only: the published image by pinned digest (0.1.12), run in a hardened container (cap-drop ALL, no-new-privileges, read-only root filesystem, loopback-only port publishing, supplied token), against public unauthenticated pages. Not approved for authenticated or secret-bearing browsing, multi-tenant serving, or host installs.

## What was reviewed

The full source tree at the pinned commit (~3,000 files), the installer, both Dockerfiles, the container entrypoint, the compose template, and `SECURITY.md` — read-only, before anything was executed. The published images for 0.1.1 and 0.1.12 were then trialled by digest in the hardened container configuration, a dedicated telemetry follow-up closed the phone-home question at code, binary, and wire level, and the Playwright, Puppeteer, and Selenium client libraries were connected for real against 0.1.12.

## How

Three independent read-only lanes (code/source, supply chain, runtime behaviour), followed by live trials under the safeguard set, a telemetry close-out with per-container network attribution, and client-library verification. Full method: [methods/review-method.md](../../methods/review-method.md).

## Key results

- **Every tested function worked under the full safeguard set** — HTML, Markdown, structured extraction, screenshots, and authenticated CDP — at sub-second speeds, with a 5–7 MB serve footprint against a 4 GB cap. All outputs from 0.1.12 are byte-identical to the 0.1.1 baseline; no regression was found between the two versions.
- **Token authentication actually rejects:** 200 with the supplied token, 401 without one, and 401 with a wrong token, tested live.
- **Telemetry: closed.** No telemetry, analytics, or phone-home code or endpoint exists in the shipped 0.1.1 or 0.1.12 binaries, and runtime observation with per-container attribution saw no unsolicited connections in any cell — idle, startup, shutdown, or page load. The only connections made were the DNS lookup and the fetch of the exact page requested.
- **Client libraries verified:** the project's example shape and a standard workload passed for Playwright, Puppeteer, and Selenium on 0.1.12, and no cookies or pages leaked between separate contexts or sessions.
- **Good defaults from the project itself:** a checksum-verified installer with a receipt, a non-root runtime user, a hardened compose template, and an unusually honest `SECURITY.md`.

## Findings worth knowing

- **High — the in-binary updater downloads and executes a shell script with no hash or signature check** (a release tag learned from the network; mitigated by receipt-matching, an interactive terminal, and an explicit prompt). A once-a-day update check to GitHub exists in the current source only — it is not in the shipped 0.1.1 or 0.1.12 binaries, cannot fire in the Docker image, and is disabled by `BLOOD_BROWSER_NO_UPDATE_NOTIFIER=1`.
- **High — workers are not a sandbox.** Page-worker hardening is three rlimits/prctl flags; there is no seccomp, Landlock, or namespacing in the product. The container is the boundary, never the product.
- **High — CLI job defaults are permissive:** `allow_private` and `allow_file` default to true on the one-shot CLI/API path, so a wrapper driving it on attacker-chosen URLs inherits SSRF and `file://` reach. The served paths override these defaults.
- **High — the release chain is unsigned.** No signing exists for the image or the release assets; checksums are same-origin, and the image is only *partially* tied to the reviewed source (the binary is byte-for-byte identical to the release asset, but three different commits appear across the tree, the attestation, and the tag). Anchor on the digest, never the tag.
- **Medium — TLS is first-party and unaudited**, with no revocation checking; verification is on by default and the construction is modern. This is why authenticated use is excluded.
- **Medium — the serve process binds the wildcard address inside its network namespace**; loopback safety rests entirely on the publish mapping. The entrypoint also prints a generated token to standard error when none is supplied — supply your own token, by file.
- **Client deviations:** popups produce no usable page through any client; Selenium needs its token as a header (it does not convey a `?token=` URL, and the project's plain-URL example shape cannot authenticate); serve mode refuses navigation to private, loopback, and LAN addresses — a security-positive behaviour that also blocks local test servers in serve mode. Downloads remain unverified.
- **CVE scan: closed.** Vendor 0.1.12 — Grype 215 matches / 117 distinct CVE IDs, Trivy 231, 0 secrets — with every finding in the Debian 12.15 base packages, none in the browser's own code, and no fixed version for any Critical/High pair. The findings were dispositioned to the vendor's packaging; the adopted artifact is now the self-build below, which scanned at zero matches. Full entry: [cve-scan.md](cve-scan.md).

## Decision and conditions

Approved for the hardened, loopback-only, public-pages pattern above, pinned to the 0.1.12 digest. Do not use for authenticated, internal, or secret-bearing pages until the TLS stack is audited; do not multi-tenant it; do not install it on a host unless the updater's trust model is acceptable (or disable the update check). Any version change requires a fresh review.

**Closing update (2026-12-29):** the standard artifact for this pattern is no longer the vendor image. A self-build of the reviewed 0.1.12 source on the Blood 0.0.26 toolchain — scanned at zero matches, verified byte-identical against the vendor image's filed outputs — was ruled the standard artifact, is housed as a hash-pinned OCI archive, and the consuming profile's pin has moved to it. See [cve-scan.md](cve-scan.md).

## Detail

- Full review and field report: [full-review.md](full-review.md)
- Consolidated security review (verdict, dispositions): [security-review.md](security-review.md)
- Lane A — code / source: [lanes/lane-a-code-source.md](lanes/lane-a-code-source.md)
- Lane B — supply chain / provenance: [lanes/lane-b-supply-chain.md](lanes/lane-b-supply-chain.md)
- Lane C — runtime / behaviour: [lanes/lane-c-runtime-behaviour.md](lanes/lane-c-runtime-behaviour.md)
- Telemetry close-out: [telemetry.md](telemetry.md)
- Client libraries: [client-libraries.md](client-libraries.md)
- CVE scan, self-build, and closing disposition: [cve-scan.md](cve-scan.md)
- Evidence: [evidence/manifest.txt](evidence/manifest.txt), [evidence/SHA256SUMS](evidence/SHA256SUMS), and the trial outputs in [evidence/](evidence/)
