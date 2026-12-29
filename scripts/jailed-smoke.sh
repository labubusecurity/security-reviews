#!/usr/bin/env bash
# jailed-smoke.sh — first execution of a reviewed program, in a bubblewrap jail.
#
# Usage: jailed-smoke.sh <fixture-dir> <log-file> <command...>
# Example:
#   jailed-smoke.sh /tmp/fbonsai-test smoke.log \
#       ~/.local/bin/fbonsai --print /tmp/fbonsai-test/tree
#
# The jail: all namespaces unshared (no network), all capabilities dropped,
# fake HOME inside the fixture dir, read-only /usr, /etc and the per-user
# install tree (~/.local). Only the fixture directory is bound writable.
# The command's output is captured to the log; verification is log-only.
#
# Notes (Fedora usr-merge): the /lib64, /lib, /bin, /sbin symlinks below are
# required or no dynamically linked binary starts. A per-user Python console
# script needs its site-packages on PYTHONPATH because the user site follows
# the (faked) HOME.
set -u
FIX=${1:?usage: jailed-smoke.sh <fixture-dir> <log-file> <command...>}
LOG=${2:?usage: jailed-smoke.sh <fixture-dir> <log-file> <command...>}
shift 2

USER_SITE=$(python3 -c 'import site; print(site.getusersitepackages())')

timeout 20 bwrap --unshare-all --cap-drop ALL --die-with-parent --new-session \
  --symlink usr/lib64 /lib64 --symlink usr/lib /lib --symlink usr/bin /bin --symlink usr/sbin /sbin \
  --ro-bind /usr /usr --ro-bind /etc /etc \
  --dir /home --dir "$HOME" --ro-bind "$HOME/.local" "$HOME/.local" \
  --proc /proc --dev /dev --tmpfs /tmp --bind "$FIX" "$FIX" \
  --setenv HOME "$FIX/home" --setenv TERM xterm-256color --setenv LANG C.UTF-8 \
  --setenv PYTHONPATH "$USER_SITE" \
  --chdir "$FIX" \
  "$@" > "$LOG" 2>&1
echo "exit=$?"
