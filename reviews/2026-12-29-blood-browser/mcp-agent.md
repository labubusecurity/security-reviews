# Blood Browser — MCP and agent/LLM modes, runtime-exercised

Date: 2026-12-29 (America/Phoenix). Subject: Blood Browser **0.1.12**,
image `ghcr.io/context-dot-dev/blood-browser` at digest
`sha256:bb87b4988bb9b401605ebaa33114ca1c26c02b321ef3805c8f7cca2148653306`.

Lane C closed MCP mode and agent mode at the code and binary level only
(TELEMETRY.md §6, remainder 3). This report runs both modes for real and
closes that remainder. Every run used the established hardened profile:
digest-pinned image, `--cap-drop ALL`, no-new-privileges, read-only
rootfs, tmpfs `/tmp`, 4 GB / 2 CPU, one scratch mount, nothing left
running afterwards. Network observation for every session was a
bpftrace capture of the `connect`/`sendto`/`sendmsg` syscalls filtered
to the test containers' network-namespace inode (read via
`/proc/<pid>/ns/net`), with a control fetch first: the control produced
exactly the two expected connections (DNS forwarder, target origin) and
nothing else, so empty cells below are true zeros.

## 1. MCP mode (stdio transport)

Server started as `blood-browser mcp` (stdio, newline-delimited
JSON-RPC) inside the hardened profile and driven by a real client: the
official MCP Python SDK (`mcp` package, `stdio_client` +
`ClientSession`) — not a hand-rolled echo. Initialise and
`tools/list` succeeded; the session then ran `goto` + `markdown`
against two public sites, both returning live page content.

Full tool list returned by the live server (24 tools, verbatim names):
`goto`, `search`, `markdown`, `html`, `screenshot`, `links`, `tree`,
`elements`, `forms`, `structured_data`, `find`, `click`, `hover`,
`fill`, `select`, `check`, `press`, `scroll`, `wait`, `extract`,
`evaluate`, `cookies`, `tabs`, `upload`.

Capture for the whole session — every destination: the DNS forwarder
(`169.254.1.1:53`, rootless Podman) and the two fetched origins
(example.com, bloodbrowser.context.dev) on :443. **Zero other
connections.** MCP mode makes no connection of its own.

### Secret Service behaviour (0.1.9 surface)

A second session was started with an opted-in grant
(`--secret-service NAME=https://example.com`). Syscall evidence
(bpftrace `execve` trace in the same namespace) shows the server
attempted exactly what the docs describe: it exec'd
`/usr/bin/secret-tool` once at startup to resolve the grant. Two facts
bound the result:

- `secret-tool` is **not present in the shipped image** (checked
  directly), and the container has no D-Bus session and no Secret
  Service. The lookup therefore cannot succeed in this image.
- The failure is graceful and fail-closed: the MCP server still
  started, listed all 24 tools, and served a `goto` normally; the
  grant was simply unavailable for the session. No D-Bus or keyring
  socket connection was attempted (the session's only connects were
  DNS + the fetched origin).

So in the container image the Secret Service source is inert —
present in code, attempted once at startup when explicitly opted in,
and incapable of reaching any keyring. On a native install with
`secret-tool` present it would resolve as documented; that path is
out of scope for this image-focused review.

### Canary secret through `fill`

A third session granted a synthetic canary secret by environment
(`--secret CANARY=<exact loopback origin>`) and used the `fill` tool
with `secret=<name>` on a form served by a logging echo server under
our control (same test network namespace). Result: the form was
submitted and the canary value arrived in the POST body **at the
granted origin only** — the intended use. The canary appears in
**none** of the MCP client's outputs or the server's stderr (the
tool results report the fill without the value), and the echo server
received only standard browser headers — no credential headers, no
cookies.

## 2. Agent/LLM mode, with a real model (Z.AI)

Provider configuration: `--provider compatible` (Chat Completions
wire), `--base-url https://api.z.ai/api/coding/paas/v4`, model
**`glm-5.4`**, credential supplied as `OPENAI_API_KEY` via a mode-600
env file, deleted after the runs. `--list-models` against the
endpoint succeeded and returned the provider's model list
(glm-4.5 … glm-5.4). The key is referred to here only as "the Z.AI
key"; it appears in no artifact of these runs (grep-verified, §3).

**Task run** (tools limited to `goto,markdown`, `--trace` on):
"Fetch example.com and bloodbrowser.context.dev; for each, give a
one-sentence summary and state its main heading exactly." The agent
completed in 12 model rounds and answered **correctly on both
ground truths**: example.com — heading "Example Domain", summary
identifying it as IANA's reserved documentation-example domain (the
agent noted the markdown tool omitted the heading and took it from
the document title the `goto` result reported — accurate: that page
has no `h1` element); bloodbrowser.context.dev — heading "A browser
written from scratch in Blood", summary identifying it as the Blood
Browser site by Context.dev.

**What the agent sends the model** (from the provider code and the
trace): Chat Completions requests carrying the conversation — a
system prompt (built-in policy plus the enabled tools' catalogue and
schemas), the user's task text, and tool results, which are the page
contents the tools returned (markdown/HTML of pages the agent
fetched). The provider credential is set as a request header on the
model connection only. Nothing else is transmitted: no host files,
no environment, no shell (the tool catalogue has no such tools).

**Capture for the task run** — every destination: DNS forwarder;
the model endpoint (both IPv6 addresses that `api.z.ai` resolves to,
12 connects ≈ the 12 model rounds, from the front process); the two
fetched origins (example.com, bloodbrowser.context.dev) on :443.
**Nothing else.**

**Key-leak-to-page test.** A second agent run fetched a page on the
logging echo server ("Open http://127.0.0.1:8899/ and return the page
main heading exactly", `--allow-private-networks`, same provider).
Answer: "Echo Page Heading" — correct. The echo server's log for
that request shows only standard browser headers (Host, User-Agent,
Accept, Sec-Fetch-*, Accept-Encoding, Accept-Language): **no
Authorization header, no provider key, no cookies**. Its capture
shows the model endpoint, DNS, and the loopback fetch — nothing
else.

**Search:** the agent's `search` tool was not exercised — the
key-backed search providers (Context.dev, Tavily, Brave) need
separate provider keys that were not in scope, and the keyless
browser-search path was not part of the task. Bounded gap, recorded
as such; the LLM + fetch path above is fully exercised.

## 3. Leak checks, one line each

- Key → fetched pages: **absent** (echo-server request log inspected
  header by header; no Authorization, no key, no cookies).
- Key → run artifacts: **absent** (byte-level grep for the key value
  across every log, output, trace and capture file the runs produced
  — zero hits outside the mode-600 key/env files themselves, both
  deleted and verified gone).
- Canary secret → MCP client-visible output: **absent** (delivered
  only to the granted origin's form, as designed).

## 4. Verdicts

- **MCP mode: works as documented.** Real client, 24 tools, live
  fetches, no unsolicited connections. Secret Service grants fail
  closed and inert in this image (no `secret-tool`, no D-Bus).
- **Agent mode: works with a real hosted model.** Z.AI `glm-5.4`
  over the OpenAI-compatible coding endpoint; bounded task answered
  correctly against ground truth; model traffic goes only to the
  configured provider; the provider key leaks nowhere.
- TELEMETRY.md §6 remainder 3 is **closed** by this report for the
  0.1.12 image.
