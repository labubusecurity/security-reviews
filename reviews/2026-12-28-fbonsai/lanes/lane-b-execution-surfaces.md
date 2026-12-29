# Lane B — Execution Surfaces

Scope: `opener.py`, `shell.py`, `cli.py`, `demo/record.py`, plus whole-repo sweeps and the callers in `app.py`/`model.py` and `pyproject.toml`. Read as text only; nothing executed.

**Verdict: PASS.** All launches are argv-list calls with the filename as a single absolute-path argument, the shell integration's only variable input is regex-locked, `cli.py` spawns nothing, and the package contains zero network code. Headline: **no `shell=True`, no `os.system`/`os.popen`, no `eval`/`exec`/`__import__`/`pickle`/`ctypes`/`runpy` anywhere in the repo.**

## What "open a file" actually does

Trigger path: Enter/`l` on a file → open with mode `auto`; `e` → editor; `o` → xdg. Special files (device/socket/fifo) are refused before any launch. The path handed over is absolute (joined onto the canonicalised current directory).

Dispatch: `auto` sends text files to the editor and everything else to `xdg-open`; `editor` forces the editor; `xdg` forces `xdg-open`. Text detection is a mimetype guess plus a NUL-byte sniff of the first 8 KiB — read-only.

Editor path — safe pattern: the command is `editor_cmd(...) + [path]`, executed with `subprocess.call` on a list with no `shell=` argument. A crafted filename containing spaces, `;`, `$(...)`, backticks, quotes or newlines is passed verbatim as a single argument — it cannot inject a command. Because the path is absolute, it also cannot be misread as an editor option flag.

xdg path — safe pattern: `xdg-open` resolved via `shutil.which`, launched detached with all streams to `/dev/null` and a new session, gated on a GUI display being present.

### Findings (open path)

- **Info / by-design — the editor is taken from the user's own environment.** `$VISUAL`/`$EDITOR` may legitimately contain arguments (split with `shlex.split`; a malformed value falls back to a single program name and simply fails). Whoever controls the user's environment already controls their shell; this is the standard Unix contract, not an injection surface from file/dir names.
- **Low / by-design — `xdg-open` delegation.** Opening a non-text file hands it to whatever desktop handler is registered for its type. That is the feature the user invoked with an explicit keypress; fbonsai adds no execution of its own.
- **Info — PATH lookups.** Fallback editors (`vi`/`nano`) and `xdg-open` resolve via `shutil.which` / normal execvp PATH search. A poisoned PATH is a pre-existing user-account compromise.

## `--shell-init` output

`shell.py` is two static string templates (POSIX and fish); the only interpolated value is the function name. The generated function writes the directory fbonsai quits on to a `mktemp` file, reads it back quoted, and `cd`s only if it is non-empty, different, and an existing directory.

The one user-controlled input is locked down: the function name must fully match `^[A-Za-z_][A-Za-z0-9_]*$` or a `ValueError` is raised and the CLI exits 2. The shell itself is restricted to `bash`/`zsh`/`fish` by argparse choices. A regression test asserts `shell_init("bash", "fb; rm -rf /")` raises. No part of the printed function derives from directory names, file names, the environment, or any other runtime data. **Finding: safe, no issue.**

## Does `cli.py` invoke a shell or external command?

**No.** It imports only argparse/codecs/locale/os/shutil/sys; `shutil` is used solely for terminal size. There is no subprocess import. Its external interactions are in-process library calls (locale setup, terminfo lookups keyed on `$TERM`) and the package's only file write: when `--cwd-file` is given, it writes the quit directory to that path (truncating, following symlinks — but the path is the invoking user's own argument, supplied by their shell wrapper via `mktemp`; self-directed only). It also sets `ESCDELAY` in its own process. No remove/unlink/rename and no `shutil.rmtree/move/copy` anywhere in `src/`.

## `demo/record.py`

Demo-only, not part of the installed package: the wheel contains only the `src/fbonsai` package, and the demo's extra dependencies are not even in the dev extras. For completeness: it uses `pty.fork()` plus `os.execvpe` with a fixed environment and a hard-coded runner string (the fake-tree path travels as an argv element, never interpolated), feeds scripted keystrokes to the pty, renders frames to the demo GIF/screenshot, and deletes only the temp directory it created. Powerful primitives used in the narrowest possible way, in code that is not distributed in the wheel and only runs when a maintainer invokes it by hand. No network.

## Network access and environment variables

**Network: none** in the installed package or the demo. No socket/urllib/requests/http imports; a sweep for `http://`/`https://` across `src/`, `demo/`, and `tests/` returns zero hits. The only "socket" mentions in `src/` are file-type classification. The sole real socket use in the repo is a test fixture creating an `AF_UNIX` socket file.

Environment reads that change behaviour (complete list for `src/`):

| Var | Effect |
| --- | --- |
| `VISUAL`, `EDITOR` | Chooses the editor program + args — the only env var that leads to execution |
| `DISPLAY`, `WAYLAND_DISPLAY` | Gates whether `xdg-open` is attempted at all |
| `TERM` | Colour capability; whether the TUI may start; passed to terminfo |
| `NO_COLOR` | Disables colour |
| `ESCDELAY` | Set (default 25) by fbonsai itself |

There is no `$OPENER` or `$BROWSER` read, no config file, no plugin loading, and no dynamic-import behaviour in the package. Tests spawn `python -m fbonsai` with argv lists — test-harness only, not shipped runtime behaviour.

## Findings summary

| # | Severity | Finding |
| --- | --- | --- |
| 1 | Info (by-design) | Editor executed from the user's own `$VISUAL`/`$EDITOR`, `shlex.split`; the filename itself is a single argv element — no filename injection possible |
| 2 | Low (by-design) | Non-text open delegates to `xdg-open`'s registered handler, on explicit keypress only |
| 3 | Info | `--cwd-file` write truncates the user-supplied path — self-directed, driven by the user's own shell wrapper |
| 4 | Info | `demo/record.py` uses `pty.fork`/`os.execvpe`/`shutil.rmtree` — demo-only, excluded from the wheel, fixed argv, own tmpdir only |
| 5 | Safe | `--shell-init` templates are static; sole interpolation (function name) is regex-validated, with a test rejecting `fb; rm -rf /` |
| 6 | Safe | No network primitives, no `eval`/`exec`/`pickle`/`ctypes`, no `shell=True`, no deletions/renames anywhere in `src/` |
