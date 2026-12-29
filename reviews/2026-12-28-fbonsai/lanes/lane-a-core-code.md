# Lane A — Core Code

Scope: `model.py`, `layout.py`, `app.py`, `scene.py`, `panel.py`, `render_ansi.py`, `render_curses.py`, `rng.py`, `theme.py`, `width.py`, `wind.py`, `__init__.py`, `__main__.py`. Read as text only; nothing executed.

**Verdict: no critical or high findings.** Core browsing is read-only and filename terminal-injection is properly sanitised. The real risks are local DoS from unbounded scans/layout on huge directories (medium ×2), plus by-design symlink following and minor race/queue issues (low).

## Findings

### 1. MEDIUM — Unbounded directory scan: no entry cap on the browsed directory
`model.py` `scan()` appends every `os.scandir` entry to a list with no limit; the sort cache then builds three more sorted lists and the listing builder copies them again per filter change. The caps elsewhere (child-count cap 1000, preview cap 200) do not apply to the main listing. An untrusted or shared directory with ~10⁶ cheap empty files forces several full in-memory copies of a million entry objects — high RAM/CPU, UI freeze or OOM. Local DoS only; no privilege boundary crossed.

### 2. MEDIUM — Layout cost scales with total subdirectory count, worst in `--print` mode
The print-mode height bound is effectively unbounded (10⁶); the packer places every branch, searching upward per branch, and the grow step may run the packer repeatedly across a 9-mode ladder × 2 passes. The text renderer then materialises the whole scene row-by-row into one string. In the TUI the screen-height bound prunes modes, but the packer still places all branches even though only a screenful is drawn. A flat directory with tens of thousands of subdirectories makes `--print` (and, to a lesser degree, opening it interactively) burn minutes of CPU and large memory. Local DoS only.

### 3. LOW — Symlinks are followed out of the browsed tree by design; no containment check anywhere
Entries are stat'ed with `follow_symlinks=True`, so a link-to-directory is classified as a directory; the child counter and the directory preview silently enumerate link targets, and navigation loads the joined path with no realpath/containment test. The realpath helper is used only for display, the layout seed, and the quit result — never as a jail. Merely browsing an untrusted directory stats/lists (read-only) the targets of any symlinks planted in it, and the navigation key enters them. This is normal file-browser behaviour and the UI marks links with `@`; it is a design property, not a sandbox escape, and the program never claims containment.

### 4. LOW — No symlink-loop / deep-tree recursion exists (positive finding)
No `os.walk` and no recursive filesystem traversal in any scoped file; each level is a single `scandir`. A symlink cycle cannot loop the program — navigation is one manual level at a time, and climbing out walks `dirname` upward and terminates at `/`. Deep nesting therefore cannot exhaust the Python stack via browsing.

### 5. LOW — Race between scan-time classification and later by-path use
Entries are stat'ed once at scan, then re-resolved by path string later: on navigation, on open, and in the panel preview (which reads up to 16 KiB and displays it). If a concurrent writer swaps a listed regular file for a symlink after the scan, the preview can display the first lines of a different file than the one listed, or navigation can enter a different directory than the one shown. Exploitable only with a live concurrent writer plus precise timing; impact is limited to showing the user (on their own terminal, with their own privileges) content they could read anyway. No exfiltration channel.

### 6. LOW — Terminal escape injection is well defended; only non-filename strings are unsanitised
Defence: `width.py` `sanitize()` replaces every character in categories Cc, Cs, Co, Cn and Cf with `?` — that covers ESC, C1 controls (including OSC 0x9D), DEL, newline/tab, bidi overrides (Cf), and lone surrogates; ZWJ is also forced to `?`. It is applied to filenames on every display path, to layout labels, to panel names and the `readlink` target, to paths, and to previewed file contents. Consequently the ANSI renderer (`--print`) and the curses renderer only ever receive sanitised filename text plus the renderer's own SGR codes — a crafted filename containing raw ESC/OSC renders as `?`s. Residual gap: owner/group names from `pwd`/`grp` and `strerror` strings are interpolated unsanitised into the status panel. Neither is controllable via an untrusted directory — it would require a malicious NSS/passwd entry or locale string. Not exploitable by browsing.

### 7. LOW — Background counter thread: unbounded work queue on huge directories
Counting is given a 30 ms synchronous budget (good), but every remaining directory entry is then enqueued into an unbounded queue for the daemon thread; each job is a `scandir` (capped at 1000 entries per directory, network filesystems skipped). A directory with very many subdirectories creates a large queue and prolonged background I/O after the UI has moved on. Stale work is generation-invalidated, which bounds wasted CPU but not queue memory at enqueue time.

### 8. INFO — Blocking-read hazard on special files is mitigated
The text sniffers read bounded chunks (8 KiB / 16 KiB), but a FIFO could block on `open`. In practice they are only called for entries not classified `special`, and classification uses the followed stat, so FIFOs/devices/sockets — including symlink-to-FIFO — are labelled and never opened. The only residual is the race in finding 5.

### 9. INFO — Encoding/Unicode handling is sound
Raw names keep `surrogateescape` bytes; `sanitize` maps surrogates to `?` before any terminal write; preview decoding uses `errors="replace"`; case-folding sort/match paths do not crash on surrogates. The curses writer catches only `curses.error`, not `UnicodeEncodeError`, but no unsanitised filename/content string can reach it (see finding 6).

### 10. INFO — Integer/size handling is safe
Python ints throughout; the human-size loop always terminates; layout buckets clamp child counts to 2²⁰; RNG call sites guard `n > 0`. No overflow/truncation issues found.

## What this program can and cannot modify on disk (lane scope)

- **Cannot:** in the scoped files there is no write path at all — no `open(..., 'w'/'a')`, no remove/unlink/rename/mkdir/rmdir/chmod, no `shutil`, no subprocess/`os.system`/eval/exec. The only `open()` calls are read-only: `/proc/mounts`, and the two text sniffers in `"rb"` mode. All other effects are in-memory (layout cache capped at 12 entries, preview cache capped at 256) or terminal output.
- **Caveat (other lanes):** the open key delegates to the opener module (Lane B), and on quit the app hands the realpath of the current directory back to the shell integration (Lane B). Those two exits are the only ways keystrokes in this code lead to anything touching disk.
