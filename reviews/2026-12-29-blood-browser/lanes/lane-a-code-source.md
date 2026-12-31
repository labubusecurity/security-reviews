# Lane A — Code / source review

**Subject:** Blood Browser 0.1.1, image `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; source at commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`. **Date:** 2026-12-29. Consolidated review: [security-review.md](../security-review.md).

Method: read-only inspection of the full source tree (3,006 files, ~47 MB; 1,699 `.blood` files). No repo code was executed. The pre-trial review's claims about install.sh, the Dockerfile, the entrypoint, and compose.yaml were re-verified against source at this commit and all confirmed (HTTPS-only download with SHA-256 verification and an install receipt, `install.sh:97-103`; Dockerfile pins `v0.1.1`, runtime user 65534:65534, `HOME=/tmp`, `Dockerfile:7,21-23`; compose hardening, `compose.yaml:9-23`).

### High

**A-H1. In-binary auto-updater downloads and executes a shell script with no hash or signature check.**
`pkg/app/update_notice.blood:118` builds a `/bin/sh -c` command that curls `install.sh` from a release tag learned from the network and runs it. The same codebase pins a hard-coded SHA-256 for the toolchain installer (`install.sh:212-218`), so the weaker check is a choice, not a limitation. Mitigations in code: it runs only for receipt-managed installs whose binary still matches its receipt, only in a foreground interactive TTY, and only after an explicit `[Y/n]` prompt. A moved or forged release tag, or a compromised repo path, yields code execution as the user.

**A-H2. Worker/page processes are not an OS sandbox — confirmed in code.**
`SECURITY.md:18-22` says so, and the code agrees: the only hardening applied to page workers is `pkg/app/worker.blood:206-216` (`RLIMIT_CORE=0`, `PR_SET_PDEATHSIG`, `PR_SET_NO_NEW_PRIVS`, optional `RLIMIT_DATA`). No seccomp, Landlock, namespaces, or chroot anywhere in `pkg/app`. Workers are spawned same-UID from the service binary. A renderer or JS-engine compromise runs with the service user's full filesystem and network rights; process separation buys crash and memory isolation only.

**A-H3. Local/CLI job defaults allow private-network and local-file fetches.**
`pkg/app/job.blood:124-125`: `allow_private = true`, `allow_file = true` by default, propagated at `pkg/app/render.blood:371`. The served paths override this (the HTTP API forces `allow_file=false`; token-gated CDP serve drops file/private access unless flags re-enable it; non-loopback serve without a token is rejected). Any wrapper driving the one-shot CLI/API job path on attacker-chosen URLs inherits SSRF-to-LAN and `file://` read capability by default.

### Medium

**A-M1. TLS is Blood-native, unaudited, with no revocation checking.**
`pkg/tls12/package.blood` states it plainly: "UNAUDITED… No cryptographer has reviewed it." Handshake (TLS 1.2 and 1.3) is implemented in `pkg/tls12` on Blood stdlib crypto — not OpenSSL/BoringSSL/Rustls. Verification is **on by default** (`pkg/tls12/certs.blood:51-53` checks chain, DNS/IP identity, and time against the system trust store) and the suite selection is modern (ECDHE only, AES-GCM/ChaCha20-Poly1305, no TLS <1.2, no 0-RTT). The finding is the absence of review, not an observed defect.

**A-M2. TLS session-ticket cache is keyed by hostname only** — not port or browser profile (`pkg/tls12/README.md`). Resumption state can cross profiles/ports for a host. **Untested** at runtime.

**A-M3. Certificate verification can be disabled per-session from every control surface** — `--insecure`, `--ignore-certificate-errors`, WebDriver `acceptInsecureCerts`, the API's `"insecure"` field, and CDP `Security.setIgnoreCertificateErrors` all land in the same switch. Standard for browser automation, but it makes the control token a TLS-integrity credential as well.

**A-M4. `packaging/source.Dockerfile` diverges from the hardened root Dockerfile** — no entrypoint, so no generated-token fallback, no healthcheck; its default serve is fail-closed (loopback, unreachable through a published port) but invites ad-hoc `--host`/token mistakes the main entrypoint was written to prevent. Two official images, materially different posture.

**A-M5. install.sh executes the staged binary before installing it** (`install.sh:41-45` runs `"$stage" version`), and the `--from DIR` path verifies the asset against a checksum file from the same supplied directory — internal consistency only. "Verified" must not be quoted for `--from` installs.

### Low

**A-L1. Entrypoint prints the generated control token to stderr** (`packaging/docker-entrypoint.sh:14-18`; 32 bytes from `/dev/urandom`). Anyone with container-log read access gets full control of that run. Confirmed live by Lane C (C-M2). Mitigation: supply a token, preferably via `BLOOD_BROWSER_TOKEN_FILE`.
**A-L2. Daily update check is a silent outbound call to GitHub** (`pkg/app/update_notice.blood:83-99`): at most once a day, interactive receipt-managed runs only, a 500 ms-bounded GET of the latest-release metadata. No identifier is sent in the request itself (**untested** at the wire level). Disable with `BLOOD_BROWSER_NO_UPDATE_NOTIFIER=1`. This is also the trigger path for A-H1.
**A-L3. install.sh appends a PATH export to the user's shell rc file** (`install.sh:57-69`; the Windows installer edits the registry PATH). Disclosed on stdout and duplicate-guarded, but it survives uninstall.
**A-L4. Build path trusts a single pinned digest for a remote shell installer** (`install.sh:211-219`). Hash-pinned, which is better than A-H1, but the digest is only as trustworthy as the repo checkout carrying it. Lockfile pinning strength of `blood pkg fetch` was not audited line-by-line (**untested** — but see Lane B, which verified `package.lock` is commit- and hash-pinned).
**A-L5. Root Dockerfile build stages are unpinned** (`ubuntu:24.04` by tag, unversioned apt packages). Rebuilds are not reproducible; the browser binary itself remains SHA-256-verified, bounding the impact. See also B-6.
**A-L6. Built-in LLM agent and search providers are outbound, key-bearing features** (`pkg/app/agent_provider.blood:45-51,120-122`): named third-party API hosts, each gated on its own API-key env var, off unless invoked. Using agent/MCP modes sends page content to the chosen provider — a conscious opt-in, never a safe default for a service wrapper. Secret grants are origin-bound and the local secret-service lookup uses a fixed path with data-only arguments.

### Positives verified in source

- **The capability claim spot-checks true:** `pkg/engine/package.blood` declares `caps: []`; the engine package contains no Fs/Net/Process/Env calls (only the `IoError` type in signatures). `pkg/netio` is the only package that touches the network. Runtime enforcement of Blood caps is **untested** in this lane.
- **The SSRF guard is thorough when enabled:** `pkg/net/policy.blood:7-71` blocks loopback, RFC1918, link-local (including the cloud metadata range), CGNAT, documentation, multicast/reserved space, and unwraps IPv4-mapped/NAT64/6to4 addresses before judging; it is applied to resolved addresses at connect time (`pkg/netio/conn.blood:211-240`), which resists DNS rebinding.
- **The cookie jar is strict:** `__Host-`/`__Secure-` prefix enforcement, domain cookies rejected on public suffixes and IP hosts, `Partitioned`/`SameSite=None` require `Secure` (`pkg/netio/jar.blood:39-51`).
- **Worker hygiene:** page-worker stdout/stderr go to `/dev/null` so page data cannot leak into server logs; the page launcher verifies its peer by `SO_PEERCRED` before handing over a socket.


---
