# Client-library verification — Playwright, Puppeteer, Selenium

Follow-up to the Blood Browser field report in [full-review.md](full-review.md). The original trial exercised
CDP directly over HTTP and a raw WebSocket; the client libraries themselves were not
connected. This report closes that gap: each library was run for real, using the
project's own published example shape plus a standard workload, and the
client-control surface was assessed for risk.

- **Date:** 29 December 2026
- **Blood Browser:** 0.1.12 (the latest release at test time), published container
  image pulled by digest (`sha256:bb87b498…`), 131 MB, running as user `65534:65534`.
  The field report in [full-review.md](full-review.md) covers 0.1.1; this follow-up deliberately tests the
  latest release, so version-specific behaviour below is 0.1.12 behaviour.
- **Clients:** playwright-core 1.66.1, puppeteer-core 26.3.0, selenium 4.55.0
  (Python), each installed only into a disposable scratch prefix/venv.
- **Configuration:** the same hardened profile as the trial — rootless Podman,
  `cap_drop: ALL`, no-new-privileges, read-only root filesystem, `tmpfs` on `/tmp`,
  4 GB / 2 CPU limits, control port published on loopback only, token supplied from
  a mode-600 file, one scratch output mount. Serve footprint during the runs:
  ~3 MB memory against the 4 GB cap.
- **Targets:** `example.com` and a synthetic local test page (form, button, and
  content injected by script after a delay). No authenticated, internal, or
  secret-bearing page was loaded. Screenshots were handled as files only.

## Verdicts

| Client | Project example (example.com: title + screenshot) | Standard workload (wait for dynamic element, type, click, read, screenshot) | Verdict |
| --- | --- | --- | --- |
| Playwright (connectOverCDP) | Works | Works — with the transport deviation in §2 | **Works, with deviations** |
| Puppeteer (connect) | Works | Works — with the transport deviation in §2 | **Works, with deviations** |
| Selenium (WebDriver Remote) | Works | Works — via a data: URL, and only with the header transport in §3 | **Works, with deviations** |

The headline claim — common Playwright and Puppeteer scripts run unmodified over
CDP, and Selenium scripts run over WebDriver — **held for the tested core
workload** (connect, navigate, title, screenshot, selector waits, typing, clicking,
text reads, clean close) on 0.1.12. The deviations are real and are listed exactly;
none of them is in the core path.

## 1. What each client did

**Playwright.** Connected with `chromium.connectOverCDP` to the loopback endpoint,
passing the token as an `Authorization: Bearer` header. The project's example ran
as published: new page, navigate to `example.com`, title returned
`"Example Domain"`, screenshot written (valid PNG). The workload then passed in
full: waited for the dynamically injected element and read its text
(`late-content-loaded`), filled the form field, clicked the button, and read the
result (`Hello, Ada`).

**Puppeteer.** Connected with `puppeteer.connect` to the same endpoint, token as a
Bearer header. Example and workload both passed in full, same results as
Playwright.

**Selenium.** Session creation succeeded and the full workload passed — but only
with the token carried as a Bearer header through the client configuration object
(`ClientConfig` `extra_headers`), which is not the shape of the project's
published example. See §3. The example leg (title + screenshot on `example.com`)
and the workload leg (dynamic element, typing, clicking, result read, screenshot)
both passed. The workload page was loaded from a data: URL for the reason in §2.

## 2. Deviation — serve mode refuses private-network navigation

In serve mode, the browser refused every navigation to a private, loopback, or
LAN address with `net::ERR_BLOCKED_BY_CLIENT` — tested with a private container
address, a loopback address, and a LAN address, over both CDP clients. A public
IP literal was *not* blocked (the fetch was attempted and timed out at the
server, a different error). A single-label intranet hostname was likewise
blocked. The one-shot CLI mode fetched the same private URLs successfully, so
the block is specific to serve mode — the mode where a remote client directs the
browser.

Consequences for this test: the synthetic page could not be served from a local
test server, so Playwright and Puppeteer ran the workload through request
interception (a public-looking hostname fulfilled by the client itself) and
Selenium ran it from a data: URL. The interactions tested are identical; the
navigation transport differs, and that is recorded here rather than smoothed
over.

Security reading: this is a meaningful built-in mitigation on exactly the
surface that needs one. A client — or anything that has taken over a client —
cannot use a serve-mode instance to fetch loopback or RFC1918 targets, which
blunts the "make it fetch any reachable address" exposure that `SECURITY.md`
warns about. It is not a complete answer: it was observed in 0.1.12 serve mode
only, CLI mode does not apply it, and bypass classes (for example a public DNS
name resolving to a private address — a public-looking hostname that resolved
to a private container address *was* blocked, which suggests resolution-based
checking, but a deliberate rebinding test was not run) remain untested.

## 3. Deviation — Selenium token transport

The server accepts exactly two token transports: an `Authorization: Bearer`
header, and a `?token=` query parameter (its own error message says so). Basic
auth is rejected. Against that:

- The project's published Selenium shape — `webdriver.Remote` with a plain
  endpoint URL — failed session creation with `Authorization Required`, as
  expected with no token.
- Putting the token in the endpoint URL as `?token=` **also failed** with
  `Authorization Required`: Selenium's Remote client does not convey the query
  string to its command requests. A user following the obvious path will
  conclude, wrongly, that the server rejected their token.
- The working path is the Bearer header via `ClientConfig(extra_headers=...)`,
  after which everything tested passed.

Playwright and Puppeteer both accepted the token as a connect-time header with
no deviation.

## 4. Deviation — popups do not produce a usable page through any client

The project lists popups among the features common scripts use over CDP. In
testing, clicking a `target=_blank` link produced no usable popup in any client:

- **Playwright:** no `popup` event within 8 s.
- **Puppeteer:** a target was created, but its page handle was null.
- **Selenium:** the window-handle count stayed at 1 after the click.

Core navigation and interaction are unaffected; multi-window workflows are,
on this evidence, not currently usable through the client libraries.
Downloads were only partially testable: under Playwright request interception
the download event fired but the download was then reported cancelled — that
result may be an artefact of interception rather than the download path itself,
and a download from a real server could not be tested in serve mode because of
§2. Downloads are therefore recorded as **unverified**, not failed. Workers
were not exercised by this workload and remain untested.

> **Superseded in part by §10 (29 December 2026, clean test).** The popup
> verdict above does not stand — under clean conditions popups work through
> all three clients. The downloads status above is replaced by the §10
> verdict. Both §4 results were artefacts of the interception / data-URL rig
> described in §2, not of the browser or the clients.

## 5. Session isolation

Tested for all three clients by setting a cookie in one context/session and
reading cookies from a second, fresh one:

- **Playwright:** two browser contexts — the second context saw **no** cookie
  from the first, and held no pages from it.
- **Puppeteer:** two incognito browser contexts — the second saw **no** cookie
  from the first.
- **Selenium:** two independent Remote sessions — the second saw **no** cookie
  from the first.

No cross-context or cross-session leakage was observed. This is isolation
between *client-created* contexts on one instance; per `SECURITY.md`, the
instance itself is still not a tenant boundary — anyone holding the token
controls the whole browser, all contexts included.

## 6. Token handling — canary test

The server token for these runs was a synthetic canary value, greppable by
design, supplied to the server from a mode-600 file and to the clients from a
mode-600 file. After all runs, the canary was searched for in: the server
container's logs, every client log, result file, screenshot, and script, and
every host process command line.

- **Found in one place:** the container's configuration as returned by
  `podman inspect` — the token was passed to the server as an environment
  variable (via a mode-600 env file), and Podman records container environment
  in inspect output. Anyone who can run `podman inspect` against the container
  can read the token. This is a property of environment-variable delivery in
  general, not of Blood Browser specifically, but it is the one real leak
  surface the test found, and it is avoidable: see the mitigation below.
- **Not found** in container logs (including after requests that carried the
  token in a `?token=` query — the server did not log it), in any client log or
  error message, in screenshots, or in any host process command line.
- A related setup finding on 0.1.12: supplying the token by file
  (`BLOOD_BROWSER_TOKEN_FILE`) alone did **not** satisfy serve mode's
  requirement when starting it with an explicit `--host` — the server refused
  to start and demanded `--token` or the environment variable. Operators who
  rely on the file path should verify their start command actually results in
  an authenticated server; an unauthenticated fallback was not observed (the
  server refused, it did not start open), which is the safe failure direction.
- The `?token=` transport remains the weakest option even though the server
  itself did not log it here: query strings are routinely captured by
  intermediaries, shell histories, and error reports in real deployments.
  Prefer the header everywhere the client supports it — all three tested
  clients do, Selenium via §3.

## 7. Threat assessment — the client-control surface

**What reachability means.** CDP, WebDriver, the HTTP endpoints, and MCP are
one control plane. Any process that can reach the port *and* present the token
can drive the browser completely: navigate anywhere the browser can reach,
read rendered pages and cookies, run script in page contexts, and take
screenshots. The token is therefore not an API key for a limited service; it
is full control of the instance. `SECURITY.md` says the same in fewer words.

**What the client workflow changes.**

- *Widens:* the token now also lives wherever clients run — in client process
  memory and configuration, and (if delivered by environment variable) in
  container inspect output on the server side, per §6. Client scripts that
  embed the token in a URL add the query-string exposure in §6. Long-lived
  client sessions hold a standing capability for their lifetime.
- *Narrows:* nothing about using the official clients reduces the server's
  power, but two observed behaviours reduce the blast radius in practice —
  serve mode's private-network navigation block (§2) limits what a hijacked
  client can fetch internally, and per-context isolation (§5) means a client
  that uses fresh contexts per task does not inherit other tasks' cookies or
  pages on the same instance.

**Threats, concretely.**

1. **Token theft = instance takeover.** From inspect output, a client config
   file, a logged URL, or process memory. Impact: full browser control,
   including any authenticated pages the instance can reach.
2. **Network reachability without the token.** Both control protocols
   rejected unauthenticated requests in every probe (401 / `Authorization
   Required`), and the server refuses to start on a non-loopback host without
   a token. The residual risk is a deployment that publishes the port beyond
   loopback *with* a weak or shared token, or a future version changing the
   refusal behaviour — worth re-probing per release.
3. **SSRF through a directed client.** A client (or an attacker who has
   compromised one) directing the browser at internal services. Partially
   mitigated by the serve-mode private-address block (§2); not mitigated for
   public addresses that resolve internally in ways not tested, and not
   mitigated at all in CLI mode.
4. **Cross-tenant leakage on a shared instance.** Not observed between
   contexts/sessions (§5), but the project itself states workers are not a
   tenant boundary: one instance should serve one trust domain.
5. **Unaudited TLS and pre-alpha status** (from the field report) apply
   unchanged to client-driven use: do not drive authenticated or internal
   pages through it.

## 8. Mitigations

| Mitigation | Status |
| --- | --- |
| Publish the control port on loopback only; never expose it to a LAN or the public internet | **Applied** in our profile |
| Always run serve mode with a token; the server refuses non-loopback starts without one — keep it that way | **Applied** (token from a mode-600 file) |
| Deliver the token by header in every client; never in a URL query string | **Applied** in these tests (Playwright/Puppeteer connect headers; Selenium `ClientConfig` headers) |
| Prefer token-by-file delivery to the server over environment variables, so the token does not appear in `podman inspect` output — noting the 0.1.12 file-delivery caveat in §6, which must be verified per start command | **Recommended** (file delivery alone did not satisfy 0.1.12 serve in this test; env delivery was used, with inspect exposure recorded) |
| Restrict who can inspect or exec into the container (rootless Podman under a dedicated user already scopes this to that user's processes) | **Applied** by the rootless, single-user run profile |
| One instance per trust domain; fresh browser contexts per task; do not share an instance across tenants | **Recommended** (isolation between contexts verified in §5; instance-level sharing remains out of scope by design) |
| Keep the browser on a segmented network with no route to internal services, so even a directed fetch has nothing internal to reach; treat serve mode's private-address block as a second layer, not the control | **Recommended** (the test network was dedicated and disposable; production placement is a deployment decision) |
| Rotate the token per deployment/run and delete token files afterwards | **Applied** in these tests (single-run canary, files removed with the scratch teardown) |
| Re-probe unauthenticated rejection and the private-address block on every version upgrade; both are behaviours, not contracts | **Recommended** |
| Do not use for authenticated, internal, or secret-bearing pages until TLS is audited | **Applied** as a standing restriction from the field report |

## 9. Method and limits of this test

Clients ran on the same host as the container, over loopback, against
`example.com` and a synthetic page. Client versions are current releases as of
the test date. Rendering differences from Chrome, media handling, and
stealth/blocking behaviour were out of scope (covered as known limits in the
field report). Workers were not exercised. Downloads are recorded as
unverified for the reason in §4 (§10 supersedes this with a clean-test
verdict, and reverses the §4 popup verdict). One further note for reproducibility: the
synthetic page was *also* fetched successfully by the one-shot CLI from inside
the test network, which is the control that attributes §2 to serve mode rather
than to the page, the server, or the network.

## 10. Downloads and popups — clean test (29 December 2026, second pass)

§4 left two statuses open: downloads **unverified** (the one attempt ran under
request interception, so its cancellation could not be attributed), and popups
**not usable** through any client (probed on the same compromised rig). This
pass retests both under clean conditions: no request interception, no data:
URLs, no synthetic pages.

- **Server:** Blood Browser 0.1.12, same published image by digest
  (`sha256:bb87b498…`), same hardened profile as §1 (rootless Podman,
  cap-drop ALL, no-new-privileges, read-only root filesystem, tmpfs on `/tmp`,
  4 GB / 2 CPU, control port on loopback only, token from a mode-600 file,
  deleted afterwards). The CDP legs ran `serve --cdp`; the Selenium leg ran
  `serve --cdp --webdriver`. Container and image were removed afterwards and
  the end state verified (nothing listening, no container, no image).
- **Targets:** a public site maintained for automation testing,
  `the-internet.herokuapp.com` — its `/download` page for downloads and its
  `/windows` page (a link that opens a second page) for popups. No
  authenticated, internal, or secret-bearing page was loaded.
- **Download file:** `IMG.JPG` from that site's download page — 331,974
  bytes, served with `Content-Disposition: attachment`. Ground truth
  established before any client ran: two direct HTTPS fetches produced
  identical bytes, SHA-256
  `0196e5a03056597fcb2baac18ad05ae947457632045380d64c99d0359670b082`.
- **Clients:** the same versions as §1 — playwright-core 1.66.1,
  puppeteer-core 26.3.0, selenium 4.55.0 — from the same disposable
  scratch installs. Popup waits were 30 s (Lane E used 8 s).

### Downloads — verdict: the browser receives the whole file, then cancels it

| Client | Trigger | Observed result |
| --- | --- | --- |
| Playwright | Clicked the file link on the public download page; `download` event awaited | Event **fired**, with the correct URL and suggested filename (`IMG.JPG`). `download.saveAs()` then failed with `download.saveAs: canceled`, and `download.failure()` reported `canceled`. No file was saved. |
| Puppeteer | Same click, with CDP download events observed (`Browser.setDownloadBehavior` accepted; download behaviour set to a browser-side directory) | `Browser.downloadWillBegin` fired; `Browser.downloadProgress` reported the transfer advancing to **331,974 / 331,974 bytes received** — then the final progress event was state **`canceled`**, not `completed`. The download directory was empty. Identical on re-run with the download directory pre-created inside the browser, and identical when the file URL was navigated to directly instead of clicked. |
| Selenium | Same click over WebDriver | Click succeeded. No file materialised anywhere in the browser's filesystem (searched after the click). Selenium's own downloadable-files API could not be used against this remote end (client message: "You must enable downloads in order to work with downloadable files"), and arbitrary CDP commands are not proxied by the WebDriver endpoint (`Unsupported CDP command Target.getTargets`), so the Selenium leg rests on the click plus the filesystem check. |

**Attribution.** Two independent clients and the raw CDP event stream agree,
and every rig explanation was tested and eliminated: there was no
interception layer in this pass; the result is the same with the download
directory pre-created; the result is the same for a link click and for direct
navigation to the file URL; the transfer itself completes (every byte
arrives, confirmed by the progress events against the ground-truth length).
What fails is the final step — the browser cancels the download at
completion instead of committing the file to disk. The server logged nothing
about any of the downloads.

**Verdict (replaces "unverified" in §4): downloads do not currently work in
serve mode on 0.1.12, through any tested client.** *(Superseded by §11:
the cancellations were caused by a configuration gate in our own profile
— a token without `--allow-local-files` — not by a browser defect.
Downloads work under the corrected profile.)* The file is fetched in
full and then cancelled; no client obtained a saved file, so no hash
comparison against ground truth was possible. Workloads that need to
retrieve files should not rely on serve-mode downloads on this release; the
one-shot CLI fetch path is a separate surface and was not retested here.

One further CDP note from this pass: attaching a CDP session to the
*browser* target failed (`Target.attachToTarget: No target with given id
found`); page-level CDP sessions worked, and the browser-level download
commands above were accepted over a page session.

### Popups — verdict: §4 is reversed; popups work through all three clients

Test page: the public `/windows` page, whose link opens
`/windows/new` in a new window. 30 s waits throughout.

| Client | Client-level result | CDP-level result |
| --- | --- | --- |
| Playwright | `popup` event **fired**; popup URL `…/windows/new`, title "New Window"; context page count went 2 → 3 | — (client level is conclusive) |
| Puppeteer | A `page` target was created for `…/windows/new`; `browser.pages()` went 2 → 3 and the popup page's title ("New Window") was readable | `Target.getTargets` showed 3 page targets, including the popup, attached |
| Selenium | Window handles went **1 → 2**; switching to the new handle gave URL `…/windows/new` and title "New Window", and switching back worked | Not available — the WebDriver endpoint does not proxy arbitrary CDP commands (see above) |

One read-timing artefact, recorded rather than smoothed over: Selenium's
first read of the new handle returned an empty URL and title; on re-check
after the page loaded, both were set correctly.

**Verdict (replaces §4): popups work through all three clients on 0.1.12
under clean conditions.** Lane E's contrary result — no popup event
(Playwright), a null page handle (Puppeteer), no new window handle
(Selenium) — was produced by the interception / data-URL rig that §2 forced,
and does not stand. Multi-window workflows are usable on this evidence.

### Consequences for the earlier sections

- §4's popup verdict and downloads status are superseded by this section
  (marked in place in §4 and §9).
- §8 gains one practical consequence, stated here rather than by editing the
  table: **do not design workloads that depend on serve-mode downloads on
  0.1.12**; re-probe downloads on every version upgrade, alongside the
  auth-rejection and private-address-block re-probes §8 already recommends.
- Everything else in §§1–9 is unchanged by this pass. Workers remain
  untested.

## 11. Download root cause — §10's verdict superseded (29 December 2026, third pass)

§10 concluded that serve-mode downloads are broken in the browser. That
conclusion was wrong about where the fault sits. A root-cause pass —
syscall tracing of the serve process plus a controlled variation matrix
against the source — shows the downloads were cancelled by a deliberate
configuration gate that our own hardened profile left closed. §10's
observations were accurate; its attribution is superseded by this section.

### The mechanism

Downloads in this browser are not staged through a temporary file. The
page process fetches the body, hands the bytes to the front process in
memory, and the front process decides whether it may write them to disk
(`pkg/app/cdp_download.blood`, `front_download`, lines 160–173 in the
reviewed source clone):

- The terminal state starts as `"canceled"` (line 160).
- It becomes `"completed"` only if the client's download behaviour is
  `allow`/`allowAndName` **and** the server's `page.files` capability is
  on (or an MCP tool-policy grants downloads) **and** the fetch did not
  fail (line 163). Only then is `save_download` called (line 176).
- `page.files` is documented in the config as "May clients read files of
  this machine, for uploads and `file:` pages, and **write downloads**?"
  (`pkg/app/cdp_front.blood`, lines 153–154; default `true`).
- But serve's CLI parsing turns it off whenever a token is in use:
  `c.page.files = c.token == "" || files`, where `files` is set only by
  the `--allow-local-files` flag (`pkg/app/cdp_cli.blood`, lines 109 and
  156–158). The source comment states the intent: "Whoever needs a token
  may be on another machine, and has no business in the files of this
  one." The help text says the same: `--allow-local-files` — "Allow file
  access with a token."

Our profile always supplies a token (a safeguard this report recommends)
and did not pass `--allow-local-files`. The gate was therefore closed on
every §10 run: the front process received the full body, skipped the
write branch entirely, and reported the default state, `canceled`. No
filesystem error was involved — the write was never attempted.

### Syscall evidence

Baseline reproduced under the exact §10 profile (Puppeteer, same public
file), with `strace -f` attached to the serve (front) process on the
host, tracing file/rename/write syscalls. The download again ended
`canceled`. The trace is demonstrably live for that process — it records
the browser's own fonts-cache write and rename in detail — and it
contains **no** `openat`, `mkdir`, or `rename` for the download path or
filename: `save_download` was never entered, so no `EROFS`, `EACCES`, or
`EXDEV` occurs anywhere in the download path. (The browser holds the body
in memory and writes it in a single `write_all` when permitted, so the
cross-filesystem-rename failure mode suspected at the outset does not
exist in this design.) The server's own stderr logs nothing about
downloads in either state — the gate is silent, which is why §10's
log-based attribution could not find it.

### Variation matrix (Puppeteer unless noted; same file, ground truth SHA-256 `0196e5a0…`)

| Run | Profile difference vs §10 baseline | Result |
| --- | --- | --- |
| Baseline | none (token, hardened, no flag) | `canceled`; no write attempted (traced) |
| A | **+ `--allow-local-files` only** | **`completed`** — file written to the scratch-mount download path, 331,974 bytes, SHA-256 matches ground truth exactly |
| C1 | hardening relaxed (writable rootfs, default capabilities), token kept, no flag | `canceled` — the other hardening settings are irrelevant |
| C2 | plain defaults, **no token**, loopback bind (files capability on by default) | **`completed`** — SHA-256 matches ground truth exactly |

The single responsible setting is the token/`--allow-local-files`
combination. Read-only rootfs, the `/tmp` tmpfs, cap-drop ALL,
no-new-privileges, and the uid were each present in run A and did not
impede the write once the gate was open. (Two earlier C2 attempts were
discarded: they reached a stale server left on the test port by another
run — identifiable by a different download-GUID format — and are not
evidence. The C2 above was re-run clean on a fresh port with the server
verified tokenless and its log clean.)

> **Correction (29 December 2026): the account of the two discarded C2
> attempts in the paragraph above is wrong.** They did not reach a stale
> Blood Browser server. See §12 for the corrected account. The rest of
> §11, including the clean C2 result and the download-gate conclusion,
> stands.

### All three clients under the corrected profile

Corrected profile = the §1 hardened profile, unchanged, plus
`--allow-local-files` on the serve command.

| Client | Result under corrected profile |
| --- | --- |
| Puppeteer | `completed`; file at the CDP download path on the writable scratch mount; SHA-256 matches ground truth |
| Selenium | `completed`; with `download.default_directory` set via `goog:chromeOptions` prefs (the WebDriver path honours that pref only when the same files capability is on — `pkg/app/webdriver_session.blood`, line 79), the file landed in the configured directory on the scratch mount; SHA-256 matches ground truth |
| Playwright | The browser-side download **completes**: the full 331,974-byte file was committed in the browser's download staging path and copied out; SHA-256 matches ground truth, and `download.failure()` reported no failure. `download.saveAs()` to a client-local path still errors (`ENOENT … copyfile '/tmp/playwright-artifacts-…'`) — Playwright-over-CDP treats the browser-side artifact path as a local path, which fails when the browser is containerised on another filesystem. That is a client-transport limitation of driving a remote browser, not a download failure; retrieve the artifact from the browser side (or share a filesystem) instead. |

### Corrected verdict and guidance

**Verdict (supersedes §10): serve-mode downloads work on 0.1.12 through
all three clients — when the server is started with
`--allow-local-files`.** With a token and without that flag, downloads
are cancelled by design, silently. §10's "do not design workloads that
depend on serve-mode downloads" is replaced by: downloads require the
flag, and the flag is a real security trade — it also enables client
file *uploads* and `file:` pages on the server host (same capability,
`pkg/app/cdp_front.blood` line 153). Enable it only inside a profile
whose filesystem exposure is already contained (as ours is: read-only
rootfs, one scratch mount, unprivileged uid), and re-probe download
behaviour on every version upgrade alongside the §8 re-probes. The
loopback run profile that reproduces the trial should add the flag if
download workloads are ever routed through it; that change is tracked
separately from this report.

## 12. Correction — the discarded C2 attempts reached a local Chrome instance (29 December 2026)

The two discarded C2 attempts described in §11 did not reach a stale
Blood Browser server left by another run. The intended Blood Browser
container had failed to start because the selected local port was
already in use. The Puppeteer clients nevertheless connected to that
port and reached the operator's local Chrome instance through its
debugging port. Twice, a client navigated that Chrome instance to the
public download page used in §10, and the script's `browser.close()`
call closed the operator's Chrome. The dashed download GUID that was
taken at the time as evidence of a stale Blood Browser server is
Chrome's download-GUID format; Blood Browser uses uppercase hex.

The two attempts remain discarded and are not evidence for any verdict
in this report. This correction does **not** change §11's substantive
conclusion: the later clean C2 run was re-run against the real
tokenless Blood Browser container on a fresh port, and the baseline,
variation A, variation C1, corrected-profile client results, source
inspection, and syscall trace were genuine container runs. The
token/`--allow-local-files` gate conclusion therefore stands.
