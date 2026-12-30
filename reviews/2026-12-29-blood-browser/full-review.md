# Blood Browser 0.1.1 + 0.1.12 — Full Review and Field Report

- **Project:** Blood Browser — a headless browser written from scratch in the Blood programming language (HTML, CSS, layout, and JavaScript in one ~26 MB binary, no Chromium), by Context.dev
- **Upstream:** https://github.com/context-dot-dev/blood-browser (MIT)
- **Source reviewed at commit:** `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`
- **Images trialled:** `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; `ghcr.io/context-dot-dev/blood-browser:0.1.12` at digest `sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306`
- **Review date:** 2026-12-29
- **Verdict:** PASS-with-notes — 0 critical, 5 high, 11 medium, 11 low (see [security-review.md](security-review.md))
- **Decision:** Approved for one pattern only: the published image by pinned digest (0.1.12), run in a hardened container (cap-drop ALL, no-new-privileges, read-only root filesystem, loopback-only port publishing, supplied token), against public unauthenticated pages. Not approved for authenticated or secret-bearing browsing, multi-tenant serving, or host installs. Any version change requires a fresh review.

## Summary

Blood Browser 0.1.1 was reviewed, scanned, and run in a hardened container configuration on 29 December 2026. Every tested function — HTML rendering, Markdown extraction, structured extraction, screenshot capture, and Chrome DevTools Protocol (CDP) control with token authentication — worked under the full safeguard set, at sub-second speeds and with a 5–7 MB memory footprint for the serving mode. This report records what was reviewed, how the trial was run, what the safeguards changed, and — plainly — what was not checked.

## 1. What was reviewed

The source was reviewed before anything was executed. The repository was cloned and held for review only; no code from it ran during the review phase.

- **Repository state:** `context-dot-dev/blood-browser` at commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`. Licence: MIT.
- **`install.sh`, read in full.** The install path downloads the release binary and a `SHA256SUMS` file over HTTPS (`curl --proto '=https'`), verifies the binary against the checksum, smoke-tests the staged binary, installs it into a prefix, and writes an install receipt recording the binary's digest. It also appends a `PATH` line to the user's shell configuration. The build path downloads a Blood toolchain installer pinned by SHA-256 and requires roughly 20 GB of RAM.
- **`Dockerfile`, read in full.** Multi-stage build pinning `VERSION=v0.1.1`. The runtime stage runs as the non-root user `65534:65534`, sets `HOME=/tmp`, and exposes port 9222.
- **Container entrypoint, read in full.** With no arguments it serves CDP and WebDriver on `0.0.0.0:9222` inside the container. If `BLOOD_BROWSER_TOKEN` is unset, it generates a random token and prints it to standard error. A token can also be supplied from a file via `BLOOD_BROWSER_TOKEN_FILE`.
- **`compose.yaml`, read in full.** The project's own template is already hardened: read-only root filesystem, `tmpfs` on `/tmp`, `cap_drop: [ALL]`, `no-new-privileges`, a 4 GB memory limit, and ports published on loopback only.
- **`SECURITY.md`, read in full.** The project states that Blood Browser has had no security audit, that its worker processes are not a sandbox and not a security boundary between tenants, that it should not be run on a machine holding secrets that cannot be afforded to lose, and that anyone who can reach the CDP, WebDriver, HTTP, or MCP ports can drive the browser, read pages and cookies, and make it fetch any reachable address — hence loopback binding and a token.

## 2. How it was tested

All runs used the published container image in the hardened configuration described in Section 6. Test content was restricted to a synthetic local page, `example.com`, and the project's own website. No authenticated, internal, or secret-bearing page was loaded at any point.

| Test | Result |
| --- | --- |
| `blood-browser version` | `blood-browser 0.1.1` |
| `html example.com` | Exit 0, 2,373 bytes of rendered Example Domain markup, ~0.46 s including container start |
| `markdown example.com` | Exit 0, 1,343 bytes of readable Markdown, ~0.48 s |
| `extract` on the project website, spec `{"heading":"h1","tagline":"p"}` | Exit 0, ~0.71 s, returned `{"heading":"A browser written\nfrom scratch in Blood","tagline":"Blood Browser by Context.dev"}` |
| `screenshot` of a synthetic page | Exit 0, valid PNG, 1280×720, 14,133 bytes, verified by parsing the PNG header. The screenshot was handled as a file only |
| CDP serve, `GET /json/version` with token | HTTP 200 |
| CDP serve, `GET /json/version` without token | HTTP 401 — authentication rejects as expected |
| CDP serve, `GET /json/new` | HTTP 200 |
| CDP over WebSocket: `Page.navigate` to `example.com`, then `Runtime.evaluate` on `document.title` | Navigation returned a frame and loader ID; the title returned `"Example Domain"` |
| Resource use in serve mode (`podman stats`) | 5.0–7.0 MB memory against the 4 GB cap, under 7% CPU |

Two scope notes, stated plainly:

- The Playwright and Puppeteer client libraries were **not** used in this trial. The CDP leg was driven directly over HTTP and a raw WebSocket, which verifies the protocol surface those libraries use, but it is not a test of the libraries themselves. **Follow-up, same day:** the client libraries were then tested for real — Playwright, Puppeteer, and Selenium against the latest release (0.1.12) — and the headline compatibility claim held for the core workload, with deviations in popup handling, Selenium token transport, and serve-mode private-network navigation. The full results are in `client-libraries.md`, which accompanies this report.
- **Independent reproduction.** The same image, at the same pinned digest, was later run a second time through a separate policy-checked execution tool built for this kind of trial. It produced `html example.com` output byte-identical to the first run (SHA-256 `2a8c9c642abfc65cece67d424b8fdad66020afb07dda9ce0fa91396eb69ba9f4`), exit 0 in 583 ms, with no container left behind afterwards.

## 3. How it was scanned

What was done:

- **Manual review** of `install.sh`, the `Dockerfile`, the entrypoint, `compose.yaml`, and `SECURITY.md`, as detailed in Section 1.
- **Image inspection.** The image was pulled by digest and its configuration inspected: 130 MB, running as user `65534:65534`, matching the reviewed Dockerfile.
- **A source-tree search for telemetry code.** The trial's first pass at this was **inconclusive**: the output was flooded by bundled public-suffix data, and no clean verdict could be drawn from it. **Follow-up, same day:** a per-directory extraction with every remaining hit manually dispositioned replaced it; see the telemetry bullet in Section 7 and `telemetry.md`.
- **A host network snapshot** (`ss`) during the serve run. It showed pre-existing host connections that could not be attributed to, or cleared of, the container. **Follow-up, same day:** replaced by a syscall-level capture filtered to the container's own network namespace, which attributes connections by construction; see Section 7 and `telemetry.md`.

What was **not** done, stated plainly:

- **No dedicated vulnerability scanner was run in this trial.** Trivy, Grype, and Syft were checked for on the test host on 29 December 2026; none was installed, and no scanner was installed for this trial. **Follow-up, same day:** the scan then landed — vendor 0.1.12 scanned with Grype, Trivy, and Syft, every finding dispositioned to the vendor image's Debian base packages, and a self-build of the reviewed source on the Blood 0.0.26 toolchain scanned at zero matches and ruled the standard artifact. The full closing entry is in `cve-scan.md`, which accompanies this report.
- **Binary telemetry: closed by the same-day follow-up.** At trial time the inconclusive source search and the unattributable network snapshot could not establish that the binary makes no unrequested connections. The follow-up (`telemetry.md`) established it three ways — full source disposition, `strings` examination of the shipped binary extracted without executing it, and an attributable runtime capture across idle, startup, fetch, page-load, and shutdown cells. The verdict and its one source-level finding are in Section 7.
- **No TLS audit exists** — the project's own documentation says its TLS code is unaudited, and this trial did not change that. This is the reason test content was restricted to public, unauthenticated pages.

## 4. What was used

- **Blood Browser:** version 0.1.1, image `ghcr.io/context-dot-dev/blood-browser:0.1.1`, digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`, 130 MB.
- **Runtime:** Podman, rootless, one-shot containers (`--rm`) plus one named serve container for the CDP checks, stopped and removed in the same session.
- **Test targets:** a synthetic local HTML page created for the trial, `https://example.com`, and `https://bloodbrowser.context.dev/`.
- **Verification tools:** SHA-256 checksums of every output file, PNG header parsing for the screenshot, `podman stats` for resource use, `ss` for the network snapshot, and HTTP status checks against the CDP endpoints.
- **Records:** a full change record of the trial — image and digest, container settings, every run, verification results, and rollback — was written at the time of the trial and retained with the evidence in Section 8.

## 5. What Blood Browser does well out of the box

- **A checksum-verified installer with a receipt.** The host installer verifies the downloaded binary against a published `SHA256SUMS` before installing it, smoke-tests it, and records the installed digest.
- **A non-root runtime by default.** The published image runs as `65534:65534`, not as root, with `HOME=/tmp`.
- **A hardened compose template shipped by the project itself.** Read-only root, `cap_drop: [ALL]`, `no-new-privileges`, a memory limit, and loopback-only ports are the project's own defaults, not aftermarket additions.
- **Token authentication that actually rejects.** The CDP HTTP surface returned 401 without the token and 200 with it, in live testing.
- **A complete engine at a small size.** HTML, CSS, layout, and JavaScript are implemented in Blood in a single ~26 MB binary — a 130 MB image — with no Chromium inside. One-shot commands completed in under a second including container start, and the serving mode held 5–7 MB of memory.
- **Process-per-page isolation.** A page that crashes, hangs, or exhausts memory ends its own process rather than the service.
- **Honest security documentation.** `SECURITY.md` states the project's limits — no audit, workers are not a sandbox, unaudited TLS — in plain terms. The safeguards in Section 6 were designed directly from those statements.

## 6. Additional safeguards we applied

Each safeguard below is listed with its measured effect on functionality. The headline result: **no tested function broke.** HTML, Markdown, extraction, screenshot, and authenticated CDP all passed under the full set, at the speeds and footprint in Section 2. Two real frictions were encountered; both are listed with the safeguards that caused them.

| Safeguard | Purpose | Effect on functionality / capability |
| --- | --- | --- |
| Ran the published image, pulled by pinned digest, instead of the host installer; `install.sh` never ran on the host | Removes install-time code execution and guarantees the exact reviewed artifact | None. The container path exposes the same CLI, CDP, and WebDriver surfaces that were tested |
| `--cap-drop ALL` and `no-new-privileges` on every run | The browser needs no Linux capabilities for this workload | None observed |
| Read-only root filesystem with `tmpfs` on `/tmp` | Nothing in the image can be modified at runtime | None observed |
| `--memory 4g --cpus 2`, no `--privileged` | Bounds the blast radius of a runaway page | None observed; serve mode used 5–7 MB of the 4 GB allowance |
| The only host mount was a single scratch output directory | The browser can write only its outputs, nowhere else | **Friction 1.** The mount needed SELinux `:Z` relabelling, and the scratch directory had to be writable by the container's uid 65534 before the screenshot could be written. A permissions adjustment, not a capability loss — after it, every output was written correctly |
| Serve port published on `127.0.0.1` only | The CDP surface is reachable only from the host itself, per `SECURITY.md` | **Friction 2.** `serve --cdp` binds loopback *inside* the container by default, which is unreachable through the published port; it needs `--host=0.0.0.0` inside the container. Host exposure remains loopback-only. A one-flag correction, found on the first serve attempt |
| Own token supplied from a mode-600 file, deleted after each run, never logged or recorded | Closes the entrypoint's default behaviour of printing a generated token to standard error, where it would land in logs | None. Authentication worked throughout, including the 401 rejection check |
| Test content restricted to a synthetic page, `example.com`, and the project's own site | Blood Browser's TLS is unaudited, so it was given nothing secret-bearing to carry | A scope limit on the trial, not on the product. No authenticated or internal page was tested, and this report claims nothing about them |
| Screenshots handled as files only, verified by header parsing | Output verification without interactive display | None |
| Container and image removed at the end; end state verified (no container, no image, nothing listening on the port, no host binary, no service or unit created) | A trial leaves no standing attack surface behind | None. Removal is the documented rollback; re-pulling by digest restores the exact artifact |
| Full change record written for the trial | Every setting, run, and result is auditable after the fact | None |

Net assessment: the safeguards reduced exposure — no host install, no capabilities, no writable image, no network-facing port, no credential in any log, nothing left running — without reducing any capability that was tested.

## 7. Findings and caveats

- **Pre-alpha software.** Blood Browser 0.1.1 and the Blood language are pre-alpha. There is no backward-compatibility commitment before 1.0, and the language's ownership checker is documented by its own project as having known gaps. Memory safety should be treated as a design goal in progress, not a proven property.
- **Unaudited TLS.** Do not use Blood Browser for authenticated, internal, or secret-bearing pages until its TLS has been audited. This trial did not do so.
- **Workers are not a sandbox.** Per the project's own `SECURITY.md`, process-per-page isolation is a reliability property, not a tenant security boundary. The container configuration in Section 6 is what provided the isolation guarantees in this trial.
- **Anyone who can reach the control ports owns the browser.** CDP, WebDriver, HTTP, and MCP access can drive the browser and make it fetch any reachable address. Loopback binding and a token are not optional hardening; they are the minimum safe configuration.
- **Telemetry: closed.** A dedicated follow-up (`telemetry.md`, which accompanies this report) closed the question the trial left open, for the shipped 0.1.1 image at its pinned digest. Runtime observation with per-container attribution (a syscall capture filtered to the container's network namespace, sensitivity proven by the deliberate test fetches it recorded) observed **no unsolicited connections** in any cell: 120 seconds of serve-mode idle, startup, shutdown, and post-load idle were all silent, and the only connections in the fetch cells were the DNS resolution (via the container runtime's built-in forwarder) and the HTTPS fetch of the exact page requested. The shipped binary, extracted and examined without being executed, contains no telemetry or analytics code or endpoint. One unsolicited-connection path does exist in the project's current source — an update check, next bullet — and it is not in the shipped binary.
- **An update check exists in the current source; it is not in the shipped binaries.** At repository HEAD, `pkg/app/update_notice.blood` makes a once-a-day unprompted GET to `api.github.com` (the releases endpoint) on ordinary interactive CLI runs, before its "[Y/n]" prompt; the request carries no version or usage data. It can fire only on a native `install.sh` install (it requires the installer receipt file), in an interactive terminal, for non-server commands, and is disabled by `BLOOD_BROWSER_NO_UPDATE_NOTIFIER=1`. The shipped 0.1.1 and 0.1.12 binaries contain no trace of it (zero `github.com` / `releases/latest` / `update_notice` strings), and the Docker image could not trigger it in any case — no receipt, and the entrypoint's `serve` command is on its skip list. Anyone installing natively from a future release built from that source should know the check is there and how to turn it off. Full characterisation in `telemetry.md`.
- **Client-library compatibility: verified with deviations in a same-day follow-up** (`client-libraries.md`). Playwright, Puppeteer, and Selenium were connected for real against 0.1.12: the project's example shape and a standard workload (selector waits, typing, clicking, text reads, screenshots, clean close) passed for all three, and no cookie or page leakage was observed between separate contexts or sessions. The deviations: popups produced no usable page through any client; Selenium needs its token as a header (its client does not convey a `?token=` URL, and the project's plain-URL example shape cannot authenticate); and serve mode refuses navigation to private, loopback, and LAN addresses — a security-positive behaviour that also means local test servers cannot be driven in serve mode. Downloads remain unverified. Separately, the project's own documentation notes that many pages still differ from Chrome in layout or detail, media is not fetched or decoded, and pages that block automated browsers will block this one. None of those limits was contradicted by anything tested here.
- **Version note.** The trial used 0.1.1 because that is the version the reviewed Dockerfile pins. The latest release, 0.1.12, has since been reviewed and put through the identical trial suite; see Section 9. Versions between 0.1.1 and 0.1.12 were not individually trialled, and nothing in this report should be read as covering any other version.

## 8. Evidence index

Trial outputs, retained with this report in `evidence/`. Each hash was verified against the trial's own record after copying.

| File | Bytes | SHA-256 |
| --- | --- | --- |
| `evidence/example.html` | 2,373 | `2a8c9c642abfc65cece67d424b8fdad66020afb07dda9ce0fa91396eb69ba9f4` |
| `evidence/example.md` | 1,343 | `f357bfda4e2a276f3b5763dadad1c974be6438ae1702667cd9134d2fec1acf15` |
| `evidence/bloodbrowser-extract.json` | 95 | `7d7f76b26c843da5726295f746516adf59372c5b33a4a8faa3da04f20322830f` |
| `evidence/synthetic.png` | 14,133 | `955e8737738dcc9fd357cecec3b82756987cd8b0158d1784066e6fa1947618af` |

`evidence/SHA256SUMS` contains the same hashes in `sha256sum` format for mechanical verification.

Key trial facts for cross-checking: image `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; reviewed source commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`; trial date 29 December 2026.

## 9. Latest release: 0.1.12 — added 29 December 2026

The 0.1.1 trial above left the later tags uncovered. On 29 December 2026 the latest release, **0.1.12** (published 28 December 2026, 05:07 UTC), was reviewed and put through the identical trial suite in the identical hardened configuration. This section is the record of that run.

### What changed between 0.1.1 and 0.1.12

The repository files reviewed for 0.1.1 were diffed between the two release tags:

- **`SECURITY.md`, `compose.yaml`: unchanged.** The project's stated security position and its hardened compose template are identical.
- **`Dockerfile`: unchanged** — it still pins `v0.1.1` as the default version for source builds; the published 0.1.12 image comes from the project's release pipeline, not from that default.
- **Container entrypoint: one addition** — `--version` / `-V` are passed through to the binary. Token handling is byte-for-byte the same, including the generate-and-print-to-stderr default that Section 6 closes with a supplied token.
- **`install.sh`: three changes** — a new `toolchain` subcommand that installs the pinned Blood toolchain and stops; the toolchain download gained `curl --retry 3` (same pinned SHA-256 for the toolchain installer); and the unsupported-CPU message no longer suggests a source build. A Windows PowerShell installer (`install.ps1`) was also added in this range; it is outside the Linux/container path used here and was not reviewed in depth.
- **Release-note items with security or behaviour relevance** (413 commits in the range; the rest are rendering, layout, and JavaScript conformance work): mixed-content requests from HTTPS pages are now blocked (0.1.10); CSP `worker-src` / `script-src` is enforced for Web Workers (0.1.10); public suffixes are rejected in `document.domain` (0.1.5); TLS subject alternative names are exposed over CDP (0.1.5); CDP rejects the unsupported `Security.enable` (0.1.5); a bounded per-page memory budget is available for `serve --cdp` (0.1.7); MCP secrets can be sourced from the Linux Secret Service (0.1.9) — relevant only to MCP mode, which this trial does not use; bounded virtual time for loaded pages is available over CDP (0.1.12). No release in the range changes token handling, the default bind, or the image's runtime user.

### Results, side by side

Image: `ghcr.io/context-dot-dev/blood-browser:0.1.12` at digest `sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306`, 131,191,716 bytes (0.1.1: 130 MB), runtime user `65534:65534`, unchanged.

| Test | 0.1.1 | 0.1.12 |
| --- | --- | --- |
| `version` | `blood-browser 0.1.1` | `blood-browser 0.1.12` |
| `html example.com` | Exit 0, 2,373 B, ~0.46 s | Exit 0, 2,373 B, ~0.37 s |
| `markdown example.com` | Exit 0, 1,343 B, ~0.48 s | Exit 0, 1,343 B, ~0.37 s |
| `extract` on the project website | Exit 0, identical JSON, ~0.71 s | Exit 0, identical JSON, ~0.66 s |
| `screenshot` of the synthetic page | Exit 0, PNG 1280×720, 14,133 B | Exit 0, PNG 1280×720, 14,133 B |
| CDP `/json/version` without token | 401 | 401 |
| CDP `/json/version` with token | 200 | 200 (Bearer header and query parameter both accepted) |
| CDP `/json/new` | 200 | 200 — via `PUT`; `GET` returns 405 on **both** versions (verified directly against 0.1.1 in this run, so this is not a regression) |
| CDP navigation + `document.title` | "Example Domain" | "Example Domain", via a page target from `PUT /json/new`; `Page.navigate` on the browser-level WebSocket returns "wasn't found" on **both** versions (also verified directly) |
| Serve footprint (`podman stats`) | 5.0–7.0 MB, under 7% CPU | 1.4–5.6 MB in two snapshots, 0.4–5.2% CPU |

**Every CLI output is byte-identical between the two versions** — the SHA-256 hashes of the HTML, Markdown, extract JSON, and screenshot match the 0.1.1 evidence exactly (see the `evidence/` files with the `-0.1.12` suffix, verified with `sha256sum -c`). Timings were modestly faster on 0.1.12 in this run; a single run on a shared host is not a benchmark, and no performance claim is made from it.

### Regressions, improvements, frictions

- **Regressions: none found.** Two apparent differences — `GET /json/new` returning 405 and the browser-level WebSocket rejecting `Page.navigate` — were checked against a freshly pulled 0.1.1 in the same session and occur identically there. They are properties of both versions, not changes.
- **Improvements:** the security-relevant release items listed above (mixed-content blocking, CSP worker enforcement, `document.domain` suffix rejection) are real hardening that 0.1.1 lacks. Nothing tested here exercises those code paths directly; they are credited from the release notes and the tag diff, not from trial evidence.
- **Both known frictions persist, unchanged:** the screenshot output mount still needs SELinux `:Z` relabelling and writability for uid 65534, and `serve --cdp` still needs `--host=0.0.0.0` inside the container to be reachable through a loopback-published port.
- One operational note: the WebSocket debugger URL returned by `/json/version` carries no token, and connecting to it without one is rejected (401) — the token must be appended to the URL or sent as a header, as the project's own documentation notes. This is the authentication working as designed.

### Recommendation

**Move the pin to 0.1.12, at digest `sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306`.** The full suite passes under the identical safeguards, every output is byte-identical to the 0.1.1 baseline, no regression was found (two candidates were tested and cleared against 0.1.1 directly), the reviewed file set is unchanged in every security-relevant respect, and the intervening releases add page-security hardening that 0.1.1 does not have. The caveats in Section 7 apply to 0.1.12 unchanged: pre-alpha, unaudited TLS, workers not a sandbox, and public unauthenticated pages only. On telemetry, the 0.1.12 binary passed the same `strings` examination as 0.1.1 (no telemetry, analytics, or update-check strings); the attributable runtime matrix behind the Section 7 verdict was run on 0.1.1.
