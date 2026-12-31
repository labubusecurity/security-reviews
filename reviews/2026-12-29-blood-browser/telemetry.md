# Blood Browser — Telemetry Question, Closed

Companion to [full-review.md](full-review.md). This document closes the one question the original
trial left open: **does the Blood Browser binary make any network connection
other than to the pages and targets it is asked to fetch?**

Tests run 29 December 2026, in rootless Podman under the same hardened
configuration as the main trial (cap-drop ALL, no-new-privileges, read-only
root filesystem, loopback-only published port, token supplied from a
mode-600 file and never logged, container and image removed afterwards).

## Verdict

> For the shipped Blood Browser **0.1.1** image at digest
> `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`:
> **no unsolicited connections were observed in any runtime test cell, and
> no telemetry, analytics, or phone-home code or endpoint exists in the
> shipped binary.** The only connections the binary made were the DNS
> resolution and the HTTPS fetch of the exact page it was asked for.
>
> One unsolicited-connection code path exists in the project's **current
> source** — a once-a-day update check to `api.github.com` (see §4). It is
> **not present in the shipped 0.1.1 or 0.1.12 binaries** and cannot fire
> in the Docker image. It affects only interactive native installs made
> with the project's own installer, it sends no usage data, and it can be
> disabled with `BLOOD_BROWSER_NO_UPDATE_NOTIFIER=1`.

## 1. Artifact identity

| Artifact | Identity |
| --- | --- |
| 0.1.1 image | `ghcr.io/context-dot-dev/blood-browser:0.1.1`, digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`, 130 MB |
| 0.1.1 binary | `/usr/local/bin/blood-browser` in the image, 26,864,592 bytes, SHA-256 `6cd83be6e387386ed6bb9106ce8cf79604e10cb27baed76771a5b1b610de897b` |
| 0.1.12 binary (strings check only) | 27,577,800 bytes, SHA-256 `d524402e482037fadcc42c19e8c83285f8bb3b5443ee7105deafb7d771e08c08`, from image digest `sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306` |
| Source reviewed | Repository HEAD `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd` (ahead of the 0.1.1 tag) |

## 2. Method

Three independent halves, so no single method's blind spot decides the
answer:

- **Code review.** Every URL/domain string in the source was extracted per
  directory (tests, benchmarks, and bundled public-suffix/Unicode/IANA data
  tables excluded) and each remaining hit manually dispositioned. The full
  disposition table is retained in the review workpapers (not published).
- **Binary strings.** The shipped binary was extracted from the image
  without executing it (create + copy only) and examined with `strings`:
  163,279 string lines, every candidate service endpoint dispositioned.
  Full results are retained in the review workpapers (not published).
- **Runtime observation with attribution.** The earlier trial's host-wide
  `ss` snapshot could not attribute connections to the container; this run
  replaced it with a syscall-level capture (bpftrace on the `connect`,
  `sendto`, `sendmsg`, and `socket` syscalls) filtered to the test
  container's own network-namespace inode. Attribution is therefore by
  construction: a captured connection is the container's, and an empty
  capture is the container's silence, not a sampling gap.
  **Control:** the deliberate `example.com` fetches in the matrix appear in
  the capture with their correct destinations (verified by decoding the raw
  sockaddr bytes), proving the capture records real fetches when they
  happen. The empty cells below are true zeros.
  One method note: the first capture script rendered IPv6 destinations
  incorrectly (`[::]`); a diagnostic re-run dumping the raw sockaddr bytes
  decoded the identical connection pattern unambiguously, and it is the
  raw-byte decode that is reported here.

## 3. Runtime results — every observed connection

| Test cell | Observed connections from the container |
| --- | --- |
| **Serve mode, idle 120 s** (server up, token-checked, no page loads) | **None.** Zero captured connections in the full window. |
| **Startup** (capture armed *before* container start; the test container was the only Blood Browser process on the host) | **None** — across start, a 25 s post-start window, stop, and a 5 s tail. |
| **CLI fetch** (`html example.com`, executed in the container) | Exactly two, both user-directed: (1) DNS — a connected-UDP socket to `169.254.1.1:53`, the rootless Podman built-in DNS forwarder, resolving `example.com`; (2) TCP to `2606:4700:10::ac42:93f3:443` — `example.com`'s AAAA address (Cloudflare) — connect succeeded, page returned, exit 0. No `sendmsg`/`sendto` destinations, no other sockets. |
| **Serve mode, CDP page load** (`PUT /json/new?https://example.com/`) | The same two-connection pattern, at load start and at no other time: DNS via the Podman forwarder, then TCP to the target's address on port 443. Page title returned: "Example Domain". |
| **Post-load idle 30 s + shutdown** (capture left armed 15 s after container stop) | **None.** |

No other destination — no vendor host, no analytics host, no update host,
no unknown IP — appears in any cell.

## 4. The one unsolicited path: the source-tree update check

The code review found exactly one code path in the project's current
source that initiates a network connection the user did not ask for:

- **Where:** `pkg/app/update_notice.blood`, invoked first on every CLI run
  (`pkg/app/main.blood`, `maybe_offer_update`).
- **What it does:** at most once per 24 hours it runs
  `curl -qfsSL --max-time 0.5 https://api.github.com/repos/context-dot-dev/blood-browser/releases/latest`
  and compares the returned tag locally. Only *after* the check does it
  print an "[Y/n]" prompt; the prompt is consent for the upgrade, not for
  the check. On "yes" it downloads and executes the new release's
  `install.sh`.
- **What it sends:** a plain GET. No version, identifier, or usage data in
  the URL or body; GitHub necessarily sees the client IP and curl's
  user-agent. It is an update check, not telemetry.
- **When it can fire — all of these required:** a native install made by
  `install.sh` (it requires the installer receipt file
  `<prefix>/bin/.blood-browser-installer`); an interactive foreground
  terminal (all of stdin/stdout/stderr are TTYs); a command **not** on the
  skip list (`serve`, `mcp`, `version`, `help`, `doctor`, `reference`,
  `--json`, `--timings` never check); neither `CI` nor
  `BLOOD_BROWSER_NO_UPDATE_NOTIFIER` set; not Windows.
- **How to disable it:** `BLOOD_BROWSER_NO_UPDATE_NOTIFIER=1` (or `CI=1`,
  or non-interactive use).

**Why it cannot affect the shipped images — two independent reasons:**

1. **It is not in the binaries.** The shipped 0.1.1 binary contains zero
   `github.com` strings, zero `releases/latest`, zero `update_notice`
   references (the URL is a string literal in the source; a compiled-in
   copy would appear in `strings`). The 0.1.12 binary was checked the same
   way: zero hits on all four patterns. The module exists at repository
   HEAD, which is ahead of both shipped releases.
2. **Its gates cannot be met in the image anyway.** The image contains no
   installer receipt, and its entrypoint runs `serve`, a skip-listed
   command.

## 5. Everything else, dispositioned

- **Analytics (Databuddy): website-only.** `cdn.databuddy.cc/databuddy.js`
  is loaded only by the project's marketing/documentation website, only
  when a build-time client ID is configured. Zero hits in the source's
  runtime packages and zero in both shipped binaries. Also zero hits, in
  source and binaries, for Plausible, PostHog, Sentry, Mixpanel, Segment,
  and any crash-reporting endpoint (crash-related strings are the
  browser's own page-crash handling).
- **LLM/search provider endpoints** (`api.anthropic.com`, `api.openai.com`,
  Google, OpenRouter, Tavily, Brave, the vendor's `api.context.dev`
  search, and loopback Ollama/llama.cpp defaults) exist as **defaults for
  user-started agent sessions only**. None is contacted unprompted: a
  provider is selected by flag, environment variable, or the presence of
  that provider's API key, inside an explicit `agent`/`run` session;
  search endpoints fire only when the agent/MCP search tool is invoked.
  With no key configured, the agent errors and contacts nothing.
- **`/metrics` in serve mode is inbound-only** — a locally served
  Prometheus surface ("local clients only"), not an outbound report.
- **Internal `std.sys.telemetry` symbols** in the binary are the Blood
  standard library's own resource sampling (cgroup/PSI counters read
  locally). No host or URL is bound to them.
- **No hardcoded DNS or DNS-over-HTTPS:** name resolution reads the system
  resolver configuration; in the container that is Podman's forwarder, as
  observed.
- **TLS certificate AIA fetching** in the engine is chain-building for a
  page the user requested — part of the user-directed fetch, not a
  separate channel.

## 6. Named remainders (bounded, with owners)

The verdict above is complete for the artifacts named in §1. Three items
are outside it, named so they are not mistaken for open questions:

1. **Future builds.** The update check exists at repository HEAD. Any
   future image or native release built from that source must be
   re-checked before the verdict is extended to it — the check is the
   one-minute `strings` grep for `api.github.com` / `releases/latest` on
   the new binary. *Owner: whoever trials a newer build.*
2. **CI workflows** (`.github/`) were not reviewed. They are the project's
   build/publish automation, not shipped runtime software, and cannot
   affect the shipped binary's behaviour. *Owner: none — out of scope by
   definition.*
3. **Modes not runtime-exercised.** The runtime matrix covered the CLI
   fetch path and serve/CDP mode of the 0.1.1 image. MCP mode and agent
   mode were closed at the code and binary level (§5) but not run; both
   are inert without explicit user invocation and configuration.
   *Owner: whoever first deploys those modes.*
   **Closed 2026-12-29** by [mcp-agent.md](mcp-agent.md): both modes
   were runtime-exercised on the 0.1.12 image — MCP over stdio with a
   real client (24 tools, live fetches, no unsolicited connections;
   Secret Service grants fail closed, no `secret-tool`/D-Bus in the
   image), and agent mode against a real hosted model (Z.AI
   `glm-5.4`), bounded task answered correctly, provider key absent
   from fetched pages and from all run artifacts.
