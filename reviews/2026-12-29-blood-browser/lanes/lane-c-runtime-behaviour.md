# Lane C — Runtime / behaviour review

**Subject:** Blood Browser 0.1.1, image `ghcr.io/context-dot-dev/blood-browser:0.1.1` at digest `sha256:47766d68c90cbbe7d8dd95dc5e9c764e66df00ca195bf46d60869b2188891888`; source at commit `ffd5efa8f0cfba6b58e37a28cc61d596fa66c7dd`. **Date:** 2026-12-29. Consolidated review: [security-review.md](../security-review.md).

Method: every check below was run live on the review host, under the established isolation only — image by digest, `--cap-drop ALL`, `no-new-privileges`, read-only rootfs with tmpfs `/tmp`, `--memory 4g --cpus 2`, no `--privileged`, a single scratch mount, serve published on loopback only, a locally generated token held in a mode-600 file and deleted after. Test content was a synthetic local page, example.com, and the project's own site. Nothing was left running by this lane; see Dependencies for the one teardown item blocked by another lane's container.

### Results

- **Identity/defaults:** `blood-browser 0.1.1`; serve runs as uid/gid 65534; image environment is only `PATH` and `HOME=/tmp`; inspect confirms read-only rootfs, unprivileged, the memory/CPU limits, and the loopback-only port binding.
- **Hardening enforced (tested):** writes to `/` and `/usr/local/bin` fail with "Read-only file system"; `/tmp` and the scratch mount are writable, as designed. `CapEff` and `CapBnd` are both `0000000000000000`; `NoNewPrivs: 1`.
- **Token auth (tested, including the case the first trial missed):** `/json/version` returns **200** with the supplied token, **401** without one, and **401 with a wrong token**, via both the header and `?token=` forms.
- **No-token default (tested):** one serve run with no token set printed a generated token to stderr (322 bytes captured, value redacted and the capture deleted; the container was `--rm`). This confirms A-L1 live. Serve logs from the supplied-token runs contained no token.
- **Functionality under hardening — no regression, no drift:** html for example.com 2,373 B and markdown 1,343 B, byte-identical in size to the first trial; structured extract returned the project's real heading/tagline JSON; screenshot of the synthetic page produced a valid 1280×720 PNG; raw CDP navigation plus `Runtime.evaluate document.title` returned "Example Domain". (The client libraries themselves — Playwright/Puppeteer — were not used in either trial; the protocol was driven directly. That compatibility claim remains **untested** here and is covered by a separate lane.)
- **Network posture (tested):** the host listener is loopback-only for the serve port. Inside the container the process binds the wildcard address — see C-M1. During the authorised example.com navigation, the only observed outbound connection was to that public origin over port 443.
- **Resource behaviour (tested):** serve idles at ~1.5 MB and sits at ~6.6 MB / under 7% CPU after navigation, against the 4 GB cap — consistent with the first trial's 5–7 MB.
- **Process containment (tested):** a synthetic page with an infinite JS loop was contained — the client returned promptly with a "page did not settle" error, no container was left running, and the separate serve process stayed responsive (200, ~6.6 MB). See C-L1 for the exit-code caveat.

### Medium

**C-M1. In-container wildcard bind; exposure safety rests entirely on the publish mapping.**
Inside its network namespace the serve process binds `0.0.0.0` on its port, and the entrypoint hardcodes that host. It is safe under the loopback-only publish mapping used here (verified), but any future wildcard publish exposes CDP and WebDriver to the network with only the bearer token as a barrier.

**C-M2. A generated token is printed to stderr when none is supplied (live confirmation of A-L1).**
Anyone or anything with container-log access — log aggregators, `podman logs`, CI capture — obtains a fully valid credential for that run. In this mode, logs must be treated as secrets. The supplied-token mode does not have the problem.

### Low

**C-L1. An unsettled (infinite-loop) page exits 0.** The render fails, stderr says so, and stdout carries the unrendered source — but the exit code is success. Callers checking only exit codes will treat a failed render as a success.
**C-L2. Bare `--help` starts the server instead of printing serve help.** With no subcommand, the entrypoint's flag case enters serve mode and generates/prints a token before printing help. A surprise long-running server, and a credential in logs, from an apparently read-only invocation. (`blood-browser help` behaves correctly.)


---
