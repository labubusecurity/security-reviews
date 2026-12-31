# Security Reviews

Structured security reviews of third-party software before it is built, installed, or run on my systems.

Every review follows the same repeatable method — pinned clone, read-only static review in three independent lanes, independent verification of the findings, a gated build, and a jailed smoke test on synthetic fixtures — and ends in an explicit decision.

- Method: [methods/review-method.md](methods/review-method.md)
- Tooling: [scripts/](scripts/)

## Reviews

| Date | Project | Verdict | Decision | Summary |
| --- | --- | --- | --- | --- |
| 2026-12-28 | [fbonsai](https://github.com/TheCrappyActionFigureMaster/fbonsai) 0.1.0 | PASS — no critical or high findings | Approved: built from the pinned clone, installed per-user, jailed smoke test passed | [summary](reviews/2026-12-28-fbonsai/summary.md) |
| 2026-12-29 | [Blood Browser](https://github.com/context-dot-dev/blood-browser) 0.1.1 + 0.1.12 | PASS-with-notes — 0 critical, 5 high findings, each bounded by the approved run pattern | Approved: hardened container, loopback-only, public unauthenticated pages only; standard artifact is the 0.0.26 self-build of the reviewed 0.1.12 source, hash-pinned OCI archive (CVE closure in the review) | [summary](reviews/2026-12-29-blood-browser/summary.md) |
