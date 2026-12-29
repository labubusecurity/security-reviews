# Security Review — Blood Browser 0.1.1

- **Subject:** Blood Browser (context-dot-dev/blood-browser), image `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; source reviewed at commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`.
- **Date:** 2026-12-29
- **Process:** three independent review lanes — (A) code/source, (B) supply-chain/provenance, (C) runtime/behaviour — each producing severity-rated findings anchored to file/line, a digest, or a live test result, consolidated here. Method: [methods/review-method.md](../../methods/review-method.md). Untested claims are labelled **untested**, not smoothed over.
- **Sanitization:** this report contains no internal hostnames, addresses, network details, or credentials. One credential was generated during testing; it was never recorded and was deleted with its container.

## Consolidated verdict: PASS-with-notes

For one specific use pattern only: **the digest-pinned image, run in a container with cap-drop ALL, no-new-privileges, a read-only root filesystem, loopback-only port publishing, and a supplied token, against public unauthenticated pages.** Under that pattern every tested function worked, every tested hardening control held, and no critical finding was made.

The notes are substantial, and they bound the approval:

- **Not approved** for multi-tenant or otherwise untrusted-user serving (workers are not a sandbox — Finding A-H2, confirmed in code and in the project's own SECURITY.md).
- **Not approved** for authenticated or secret-bearing browsing (TLS is first-party and unaudited — A-M1).
- **Not approved** as a host install for anyone unwilling to accept the in-binary updater's trust model (A-H1) and the unsigned release chain (B-1).
- One open item is **pending other work**, not resolved here: a CVE scan of the image (pending scanner tooling). The wire-level telemetry close-out has since landed — see [telemetry.md](telemetry.md) and the updated dispositions below.

### Severity summary

| Lane | Critical | High | Medium | Low |
|---|---|---|---|---|
| A — code/source | 0 | 3 | 5 | 6 |
| B — supply chain | 0 | 2 | 4 | 3 |
| C — runtime | 0 | 0 | 2 | 2 |
| **Total** | **0** | **5** | **11** | **11** |

---

## Lane reports

- Lane A — code / source: [lanes/lane-a-code-source.md](lanes/lane-a-code-source.md)
- Lane B — supply chain / provenance: [lanes/lane-b-supply-chain.md](lanes/lane-b-supply-chain.md)
- Lane C — runtime / behaviour: [lanes/lane-c-runtime-behaviour.md](lanes/lane-c-runtime-behaviour.md)

## Disposition of every known open item

| # | Open item | Disposition |
|---|---|---|
| 1 | **Telemetry in the binary** (earlier grep inconclusive) | **Closed.** Wire-level close-out has landed: [telemetry.md](telemetry.md). Lane A re-ran the search properly (source extensions only, bundled data excluded): no analytics/telemetry/beacon code exists in the source. The only non-user-directed outbound destinations in source are the daily update check (A-L2, interactive receipt-managed installs only, disableable) and the opt-in, key-gated agent/search providers (A-L6). Page-facing `Navigator.sendBeacon` is a web API the browser implements for pages, not phone-home. Lane C made no telemetry claim. The earlier *inconclusive* network snapshot is superseded: the telemetry follow-up observed no unsolicited connections in any runtime cell, with per-container attribution. |
| 2 | **TLS unaudited** | **Confirmed and carried as A-M1 — an accepted-risk finding, not closed.** Verification is on by default and the construction is modern (Lane A), but the implementation is first-party and unreviewed, with no revocation checking. This is the reason the verdict excludes authenticated/secret-bearing use. Runtime TLS failure behaviour is **untested**. |
| 3 | **Workers are not a sandbox** (SECURITY.md) | **Confirmed in code and carried as A-H2 — disposition: mitigated by deployment pattern, never by the product.** The container isolation in the approved pattern (cap-drop ALL, read-only, non-root, loopback) is the actual boundary. Blood Browser must not be multi-tenanted or exposed to untrusted users on the strength of its own process model. |
| 4 | **Entrypoint token-to-stderr default** | **Closed as characterised; mitigation verified.** Confirmed in source (A-L1) and live (C-M2): the default generates a token and prints it to stderr. The approved pattern supplies its own token from a mode-600 file, which avoids the default entirely, and serve logs in that mode were verified token-free. Residual risk exists only for operators who run the default mode — for them, container logs are secrets. |
| 5 | **Supply-chain reproducibility: can the image be tied to the reviewed source?** | **Closed with findings: PARTIALLY TIED (Lane B verdict).** Image binary ≡ release asset, byte-for-byte (amd64; arm64 **untested**). Image/release are **not** tied to the reviewed commit — three distinct commits, an unsigned provenance attestation, no signing anywhere (B-1, B-2), the published image is built from release assets rather than source (B-3), on self-hosted runners (B-5), behind mutable tags (B-4). Trust therefore rests on the publisher's account, pipeline, and runner fleet, and on digest pinning by the consumer. Anyone re-running this review should anchor on the digest, never the tag. |
| 6 | **Dependency / bundled-data provenance** | **Closed with findings.** Fully inventoried by Lane B: Blood package dependencies are commit- and blake3-hash-pinned in `package.lock`; the toolchain is version- and sha256-pinned; bundled data (Public Suffix List, Unicode/CLDR, Liberation Sans subset, WHATWG tables, AV1 tables) is attributed in `THIRD-PARTY.md` and shipped in the image. Carried findings: PSL snapshot has no version/date (B-8), MPL-2.0 text is link-only, Unicode data version is not stated in `THIRD-PARTY.md` (**untested**), and test corpora are fetched at build/test time rather than vendored — the lock governing those fetches was out of scope (**untested**). |
| 7 | **CVE / vulnerability scan of the image** | **Pending scanner tooling — not done, not claimed.** No scanner (Trivy/Grype/Syft) exists on the review host, and no lane installed one. Scanner-based checks are marked pending throughout; this verdict does not cover known-CVE status of the image's OS packages or the binary. |
| 8 | **Playwright/Puppeteer client compatibility** | **Closed by a follow-up:** [client-libraries.md](client-libraries.md) — Playwright, Puppeteer, and Selenium verified against 0.1.12, with deviations. |

## Dependencies and remaining work

- **Scanner tooling** (Trivy/Grype/Syft): when available, a CVE scan of the pinned digest should be appended to this review; item 7 above and the verdict's scope change only when that lands.
- **Telemetry:** closed — [telemetry.md](telemetry.md).
- **Client libraries:** closed — [client-libraries.md](client-libraries.md).
- **Teardown:** all containers created by the review lanes were removed, nothing was left listening, and the 0.1.1 image was removed at the close of the telemetry follow-up.

## Bottom line

Blood Browser 0.1.1 does several things genuinely well out of the box — a checksum-verified installer that aborts on mismatch, a non-root runtime, a hardened compose template, token auth that actually rejects (including wrong tokens), and a capability-shaped engine whose page code holds no host services in source. The review's weight sits where the project's own SECURITY.md puts it: an unaudited TLS stack, workers that are not a sandbox, and a release chain with no signatures — all three are properties to design around, and the container pattern used here does. Within that pattern, and for public unauthenticated work, the verdict is **PASS-with-notes**. Outside it, this review does not approve the product.
