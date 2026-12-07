#!/usr/bin/env bash
# Build and install the ooRexx this repository builds against: ooRexx's
# main/trunk, from its Subversion repository, with CMake (Release).
#
#   scripts/setup-oorexx.sh <prefix>
#
# Linux, macOS, and Windows under Git Bash with MSVC's environment already
# set (ilammy/msvc-dev-cmd). Prints, as its last line, the folder that has
# bin, include and lib (on Windows the binaries are in the folder itself,
# so that folder goes into PATH: see the workflow).
#
# Environment:
#   OOREXX_REV   the revision of main/trunk; empty or HEAD for the newest.
#                Nothing is pinned: by default it is whatever is newest
#                when the script runs.
#   OOREXX_SRC   a folder that already has main/trunk exported at
#                OOREXX_REV (the CI exports it once, in a Linux job, as
#                the Windows runners have no svn); then svn is not needed.
#
# An export is not a working copy, so the revision is given to CMake with
# -DORX_BLD_LVL; without it the build would say it is revision 0.
#
# This file is under the GNU Library General Public License version 2
# (see LICENSE at the root of this repository).

set -euo pipefail
[ $# -eq 1 ] || { echo "usage: $0 <prefix>" >&2; exit 2; }
PREFIX=$1
SVN_URL="https://svn.code.sf.net/p/oorexx/code-0/main/trunk"

# SourceForge now and then refuses a connection: up to five attempts.
svn_try() {
  local n=1
  until "$@"; do
    [ "$n" -lt 5 ] || { echo "failed after $n attempts: $*" >&2; return 1; }
    echo "attempt $n failed, again in $((n * 10)) s: $*" >&2
    sleep $((n * 10)); n=$((n + 1))
  done
}

REV="${OOREXX_REV:-}"
if [ -z "$REV" ] || [ "$REV" = HEAD ]; then
  REV=$(svn_try svn info --show-item last-changed-revision "$SVN_URL")
fi
case "$REV" in ''|*[!0-9]*) echo "not a revision: \"$REV\"" >&2; exit 1 ;; esac

WORK="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/oorexx-r$REV"
SRC="${OOREXX_SRC:-$WORK/src}"
BLD="$WORK/build"
mkdir -p "$WORK" "$PREFIX"
if [ ! -f "$SRC/CMakeLists.txt" ]; then
  echo "== exporting main/trunk r$REV" >&2
  rm -rf "$SRC"
  svn_try svn export -q -r "$REV" "$SVN_URL" "$SRC"
fi

windows=no
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) windows=yes ;; esac
if [ $windows = yes ]; then
  # Native paths for CMake and MSVC; Ninja comes with Visual Studio.
  SRC=$(cygpath -m "$SRC"); BLD=$(cygpath -m "$BLD"); PREFIX=$(cygpath -m "$PREFIX")
  set -- -G Ninja
else
  set --
fi

echo "== building ooRexx main/trunk r$REV" >&2
cmake -S "$SRC" -B "$BLD" "$@" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" -DORX_BLD_LVL="$REV" \
      -DBUILD_DOCS=OFF > "$WORK/cmake.log" 2>&1 \
  || { tail -40 "$WORK/cmake.log" >&2; exit 1; }
# --parallel with no number lets make start every job at once.
jobs=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo "${NUMBER_OF_PROCESSORS:-2}")
cmake --build "$BLD" --config Release --parallel "$jobs" > "$WORK/build.log" 2>&1 \
  || { tail -60 "$WORK/build.log" >&2; exit 1; }
cmake --install "$BLD" --config Release > "$WORK/install.log" 2>&1 \
  || { tail -30 "$WORK/install.log" >&2; exit 1; }

if [ $windows = yes ]; then
  # ooRexx installs flat on Windows, with the headers and the import
  # libraries in api\; the build scripts look in include and lib.
  mkdir -p "$PREFIX/include" "$PREFIX/lib"
  cp "$PREFIX"/api/*.h "$PREFIX/include/"
  cp "$PREFIX"/api/*.lib "$PREFIX/lib/"
fi
echo "$PREFIX"
